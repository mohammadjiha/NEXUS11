import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/coach/data/coach_repository.dart';

void main() {
  test('coach feedback persists notification and cooldown together', () async {
    final db = FakeFirebaseFirestore();
    final auth = MockFirebaseAuth(mockUser: MockUser(uid: 'coach'), signedIn: true);
    await db.collection('users').doc('player').set({'uid': 'player'});
    final repo = CoachRepository(firestore: db, auth: auth);
    await repo.sendAlert('player', 'Workout feedback', 'Use a lighter weight', type: 'feedback');
    final docs = (await db.collection('users').doc('player')
        .collection('notifications').get()).docs;
    expect(docs.length, 1);
    expect(docs.single.data()['body'], 'Use a lighter weight');
    expect(docs.single.data()['senderId'], 'coach');
    expect((await db.collection('users').doc('player').get()).data()?['lastNotifAt'], isNotNull);
  });
  test('signed-out feedback fails instead of reporting false success', () async {
    final repo = CoachRepository(firestore: FakeFirebaseFirestore(), auth: MockFirebaseAuth());
    await expectLater(repo.sendAlert('player', 'Title', 'Message'), throwsStateError);
  });
}
