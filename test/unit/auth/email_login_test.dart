import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/domain/email_login_attempt.dart';
import 'package:nexus/src/features/auth/services/email_login_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _project = 'nexus-90e55';
final _nonce = 'ab' * 32;

EmailLoginAttempt _attempt({int? createdAt, String nonce = ''}) =>
    EmailLoginAttempt(
      uid: 'u1',
      email: 'player@example.com',
      authTime: 1000,
      nonce: nonce.isEmpty ? _nonce : nonce,
      createdAt: createdAt ?? 5000,
    );

Uri _action({
  String host = '$_project.firebaseapp.com',
  String mode = 'verifyEmail',
  String code = 'CODE',
  String? continueNonce,
}) => Uri.https(host, '/__/auth/action', {
  'mode': mode,
  'oobCode': code,
  'continueUrl':
      'https://$_project.firebaseapp.com/login_email'
      '?attempt=${continueNonce ?? _nonce}',
});

Uri _wrapped(Uri action) => Uri.https(
  '$_project.firebaseapp.com',
  '/__/auth/links',
  {'link': action.toString()},
);

// ignore: must_be_immutable
class _SpyUser extends MockUser {
  _SpyUser() : super(uid: 'u1', email: 'player@example.com');
  final sent = <ActionCodeSettings?>[];
  @override
  Future<void> sendEmailVerification([
    ActionCodeSettings? actionCodeSettings,
  ]) async {
    sent.add(actionCodeSettings);
  }
}

void main() {
  group('EmailLoginAttempt', () {
    test('matches only the same account, session and window', () {
      final a = _attempt();
      bool m({
        String uid = 'u1',
        String email = 'player@example.com',
        int authTime = 1000,
        int now = 6000,
      }) => a.matches(uid: uid, email: email, authTime: authTime, now: now);

      expect(m(), isTrue);
      expect(m(uid: 'u2'), isFalse);
      expect(m(email: 'other@example.com'), isFalse);
      expect(m(authTime: 2000), isFalse, reason: 'an earlier sign-in');
      expect(m(now: 4000), isFalse, reason: 'clock before creation');
      expect(
        m(now: 5000 + EmailLoginAttempt.lifetime.inMilliseconds),
        isFalse,
        reason: 'expired',
      );
    });

    test('round-trips and rejects malformed records', () {
      final a = _attempt();
      final back = EmailLoginAttempt.fromJson(a.toJson())!;
      expect(back.nonce, a.nonce);
      expect(back.createdAt, a.createdAt);
      expect(
        EmailLoginAttempt.fromJson({...a.toJson(), 'nonce': 'xyz'}),
        isNull,
      );
      expect(EmailLoginAttempt.fromJson({...a.toJson(), 'uid': 7}), isNull);
    });
  });

  group('emailLoginAction', () {
    test('unwraps the Hosting link to the verifyEmail action', () {
      final action = _action();
      expect(emailLoginAction(_wrapped(action), _project), action);
      expect(emailLoginAction(action, _project), action);
    });

    test('rejects other hosts, schemes and actions', () {
      expect(
        emailLoginAction(_action(host: 'evil.example.com'), _project),
        isNull,
      );
      expect(
        emailLoginAction(
          Uri.https('evil.example.com', '/x', {'link': _action().toString()}),
          _project,
        ),
        isNull,
      );
      expect(
        emailLoginAction(_action(mode: 'resetPassword'), _project),
        isNull,
      );
      expect(
        emailLoginAction(_action(mode: 'verifyAndChangeEmail'), _project),
        isNull,
      );
      expect(emailLoginAction(_action(code: ''), _project), isNull);
      expect(
        emailLoginAction(Uri.parse('/__/auth/links?link=x'), _project),
        isNull,
      );
    });

    test('ties the action to the attempt nonce', () {
      final a = _attempt();
      expect(emailActionMatchesAttempt(_action(), a, _project), isTrue);
      expect(
        emailActionMatchesAttempt(
          _action(continueNonce: 'cd' * 32),
          a,
          _project,
        ),
        isFalse,
      );
    });
  });

  group('EmailLoginService', () {
    late _SpyUser user;
    late MockFirebaseAuth auth;
    late SharedPreferences prefs;
    late EmailLoginService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      user = _SpyUser();
      auth = MockFirebaseAuth(signedIn: true, mockUser: user);
      service = EmailLoginService(auth, prefs, projectId: _project);
    });

    test(
      'send asks Firebase for an in-app link carrying a fresh nonce',
      () async {
        await service.send();
        final pending = await service.pending();
        expect(pending, isNotNull);
        expect(user.sent, hasLength(1));
        final settings = user.sent.single!;
        expect(settings.handleCodeInApp, isTrue);
        expect(settings.androidPackageName, EmailLoginService.appId);
        expect(settings.iOSBundleId, EmailLoginService.appId);
        expect(
          Uri.parse(settings.url).queryParameters['attempt'],
          pending!.nonce,
        );
      },
    );

    test('a second link inside the cooldown is refused', () async {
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
      expect(user.sent, hasLength(1));
    });

    test('an attempt from an earlier session is discarded', () async {
      await prefs.setString(
        'email_login_attempt_v1',
        jsonEncode(
          _attempt(createdAt: DateTime.now().millisecondsSinceEpoch).toJson(),
        ),
      );
      // authTime 1000 never equals the mock session's sign-in time.
      expect(await service.pending(), isNull);
      expect(prefs.getString('email_login_attempt_v1'), isNull);
    });

    test('verify rejects a link not sent for this sign-in', () async {
      await expectLater(
        service.verify(_wrapped(_action())),
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.code,
            'code',
            'invalid-action-code',
          ),
        ),
        reason: 'nothing pending',
      );

      await service.send();
      await expectLater(
        service.verify(_wrapped(_action(continueNonce: 'cd' * 32))),
        throwsA(isA<FirebaseAuthException>()),
        reason: 'an older link',
      );
    });

    test('clear drops the pending attempt and any queued link', () async {
      await service.send();
      emailLoginLink.value = _action();
      await service.clear();
      expect(await service.pending(), isNull);
      expect(emailLoginLink.value, isNull);
    });
  });
}
