import 'dart:async';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';
import 'package:nexus/src/features/user/models/user_model.dart';

class _Resolver implements MultiFactorResolver {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MfaRequired extends FirebaseAuthException
    implements FirebaseAuthMultiFactorException {
  _MfaRequired(this.resolver) : super(code: 'multi-factor-auth-required');
  @override
  final MultiFactorResolver resolver;
}

class _FirstFactorAuth extends MockFirebaseAuth {
  _FirstFactorAuth(this.failure);
  final FirebaseAuthException failure;
  String? receivedPassword;
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    receivedPassword = password;
    throw failure;
  }
}

class _Profiles extends UserRepository {
  _Profiles() : super(FakeFirebaseFirestore());
  int reads = 0;
  @override
  Future<UserModel?> getUser(String uid) async {
    reads++;
    throw StateError('profile-check-reached');
  }
}

class _Credential implements UserCredential {
  @override
  User get user => MockUser(uid: 'member');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'a pending second factor never starts profile access; completion resumes gym checks',
    () async {
      final resolver = _Resolver();
      final auth = _FirstFactorAuth(_MfaRequired(resolver));
      final profiles = _Profiles();
      final repository = AuthRepository(auth, profiles);
      final proof = Completer<UserCredential>();
      repository.mfaChallengeHandler = (actual) {
        expect(actual, same(resolver));
        return proof.future;
      };
      final signIn = repository.signInWithEmail(
        'member@example.com',
        ' password ',
      );
      final assertion = expectLater(signIn, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      expect(profiles.reads, 0);
      expect(auth.receivedPassword, ' password ');
      proof.complete(_Credential());
      await assertion;
      expect(profiles.reads, 1);
    },
  );

  test('cancelling MFA cannot fall through to a signed-in profile', () async {
    final auth = _FirstFactorAuth(_MfaRequired(_Resolver()));
    final profiles = _Profiles();
    final repository = AuthRepository(auth, profiles);
    repository.mfaChallengeHandler = (_) async =>
        throw FirebaseAuthException(code: 'user-cancelled');
    await expectLater(
      repository.signInWithEmail('member@example.com', 'password'),
      throwsA(
        isA<FirebaseAuthException>().having(
          (e) => e.code,
          'code',
          'user-cancelled',
        ),
      ),
    );
    expect(profiles.reads, 0);
  });

  test(
    'an MFA-required error without a challenge handler fails closed',
    () async {
      final failure = _MfaRequired(_Resolver());
      final profiles = _Profiles();
      final repository = AuthRepository(_FirstFactorAuth(failure), profiles);
      await expectLater(
        repository.signInWithEmail('member@example.com', 'password'),
        throwsA(same(failure)),
      );
      expect(profiles.reads, 0);
    },
  );

  test('wrong passwords do not launch a second-factor challenge', () async {
    final profiles = _Profiles();
    final repository = AuthRepository(
      _FirstFactorAuth(FirebaseAuthException(code: 'invalid-credential')),
      profiles,
    );
    repository.mfaChallengeHandler = (_) => throw StateError('must not run');
    await expectLater(
      repository.signInWithEmail('member@example.com', 'wrong'),
      throwsA(isA<WrongCredentialsException>()),
    );
    expect(profiles.reads, 0);
  });
}
