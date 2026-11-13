import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/auth/data/auth_repository.dart';
import 'package:nexus/src/features/user/data/user_repository.dart';

// Sign-up no longer asks "player / coach / owner?": the role comes from the
// club's allow-list (gyms/{gymId}/memberEmails/{email}), which the super admin
// or the club fills in. These pin that down.
void main() {
  late FakeFirebaseFirestore db;
  late MockFirebaseAuth auth;
  late AuthRepository repo;

  setUp(() async {
    db = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(
        uid: 'p1',
        email: 'New.Player@example.com',
        isEmailVerified: true,
      ),
    );
    repo = AuthRepository(auth, UserRepository(db));
    await db.collection('gyms').doc('G1').set({'name': 'Alpha'});
  });

  test('the allow-list role wins over whatever role the app sent', () async {
    await db
        .collection('gyms')
        .doc('G1')
        .collection('memberEmails')
        .doc('new.player@example.com')
        .set({'role': 'player', 'status': 'active'});

    final ok = await repo.syncCurrentUserAfterEmailVerified(
      profile: const AuthProfileInput(gymId: 'G1', role: 'coach'),
    );

    expect(ok, isTrue);
    final user = await db.collection('users').doc('p1').get();
    expect(user.data()?['role'], 'player');
    expect(user.data()?['gymId'], 'G1');
    expect(await repo.inviteRoleForCurrentUser('G1'), 'player');
  });

  test('an email the club did not allow is still refused', () async {
    await expectLater(
      repo.syncCurrentUserAfterEmailVerified(
        profile: const AuthProfileInput(gymId: 'G1', role: 'player'),
      ),
      throwsA(isA<FirebaseAuthException>()
          .having((e) => e.code, 'code', 'email-not-in-gym')),
    );
    expect((await db.collection('users').doc('p1').get()).exists, isFalse);
    expect(await repo.inviteRoleForCurrentUser('G1'), isNull);
  });

  test('an allow-list entry that was switched off gives no role', () async {
    await db
        .collection('gyms')
        .doc('G1')
        .collection('memberEmails')
        .doc('new.player@example.com')
        .set({'role': 'player', 'status': 'removed'});
    expect(await repo.inviteRoleForCurrentUser('G1'), isNull);
  });
}
