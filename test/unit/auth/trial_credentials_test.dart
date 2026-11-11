import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/trial/data/trial_credentials.dart';

class _Info implements UserInfo {
  @override
  String get providerId => 'password';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User extends MockUser {
  _User({this.fail = false}) : super(email: 'original@example.com');
  final bool fail;
  int updates = 0;
  @override
  List<UserInfo> get providerData => [_Info()];
  @override
  Future<void> updatePassword(String password) async {
    updates++;
    if (fail) throw FirebaseAuthException(code: 'network-request-failed');
  }

  @override
  Future<User> unlink(String providerId) =>
      throw StateError('must never unlink');
}

void main() {
  test(
    'retry with the same email updates password without unlinking',
    () async {
      final user = _User();
      await linkTrialCredentials(user, 'Original@example.com', 'newPassword');
      expect(user.updates, 1);
    },
  );
  test('different email leaves the original sign-in intact', () async {
    final user = _User();
    await expectLater(
      linkTrialCredentials(user, 'other@example.com', 'newPassword'),
      throwsA(isA<FirebaseAuthException>()),
    );
    expect(user.updates, 0);
    expect(user.email, 'original@example.com');
  });
  test('failed password update preserves the linked provider', () async {
    final user = _User(fail: true);
    await expectLater(
      linkTrialCredentials(user, 'original@example.com', 'newPassword'),
      throwsA(isA<FirebaseAuthException>()),
    );
    expect(user.providerData.single.providerId, 'password');
  });
}
