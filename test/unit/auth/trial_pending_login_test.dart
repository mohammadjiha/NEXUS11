import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';
import 'package:nexus/src/features/user/models/user_model.dart';
import 'package:nexus/src/features/trial/domain/trial_info.dart';

class _Profile extends UserRepository {
  _Profile() : super(FakeFirebaseFirestore());
  @override
  Future<UserModel?> getUser(String uid) async => null;
}

class _Credential implements UserCredential {
  @override
  User get user => MockUser(
    uid: 'pending',
    email: 'pending@example.com',
    phoneNumber: '+962790000001',
    isEmailVerified: false,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends MockFirebaseAuth {
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async => _Credential();
}

void main() {
  test(
    'pending requester can resume without verifying email or creating a player profile',
    () async {
      final profile = _Profile();
      final result = await AuthRepository(
        _Auth(),
        profile,
      ).signInWithEmail('pending@example.com', 'password123');
      expect(result.user!.uid, 'pending');
      expect(await profile.getUser('pending'), isNull);
    },
  );
  test('activation deadline closes an approved but unopened trial', () {
    final deadline = DateTime.utc(2026, 11, 12);
    final trial = TrialInfo(status: TrialStatus.approved, activateBy: deadline);
    expect(
      trial.endedAt(deadline.subtract(const Duration(seconds: 1))),
      isFalse,
    );
    expect(trial.endedAt(deadline), isTrue);
  });
}
