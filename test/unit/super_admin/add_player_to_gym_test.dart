import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/data/gym_lookup.dart';
import 'package:nexus/src/features/coach/data/coach_repository.dart';

AddPlayerInput _input({String? gymCode, String? coachUid}) => AddPlayerInput(
      firstName: 'Sami',
      lastName: 'Ali',
      email: 'sami@example.com',
      password: 'Temp1234',
      phone: '0790000000',
      dateOfBirth: DateTime(2000),
      assignedCoachName: '',
      assignedCoachUid: coachUid,
      weight: 80,
      height: 180,
      bodyFat: 15,
      muscleMass: 35,
      goal: 'build_muscle',
      gender: 'male',
      fitnessLevel: 'beginner',
      trainingMode: 'gym_only',
      subscriptionPlan: 'Standard',
      subscriptionStart: DateTime(2026, 1, 1),
      durationMonths: 1,
      totalAmount: 0,
      discountAmount: 0,
      amountPaid: 0,
      paymentMethod: 'cash',
      gymCode: gymCode,
    );

void main() {
  group('resolveGymByCode', () {
    late FakeFirebaseFirestore db;

    setUp(() async {
      db = FakeFirebaseFirestore();
      await db.collection('gyms').doc('111111').set(
          {'name': 'Alpha', 'gymCode': '111111', 'isActive': true});
      await db.collection('gyms').doc('legacy').set(
          {'name': 'Legacy', 'gymCode': 222222});
      await db.collection('gyms').doc('old').set(
          {'name': 'Old', 'gymCode': '333333', 'archived': true});
    });

    test('finds a gym by its document id', () async {
      final g = await resolveGymByCode(db, ' 111111 ');
      expect(g?.id, '111111');
      expect(g?.name, 'Alpha');
    });

    test('finds a gym by a numeric legacy club code', () async {
      final g = await resolveGymByCode(db, '222222');
      expect(g?.id, 'legacy');
      expect(g?.code, '222222');
    });

    test('returns null for an unknown code', () async {
      expect(await resolveGymByCode(db, '999999'), isNull);
      expect(await resolveGymByCode(db, ''), isNull);
    });

    test('refuses an archived club', () async {
      expect(() => resolveGymByCode(db, '333333'), throwsStateError);
    });

    test('refuses a code shared by two clubs', () async {
      await db.collection('gyms').doc('dup1').set({'gymCode': '444444'});
      await db.collection('gyms').doc('dup2').set({'gymCode': '444444'});
      expect(() => resolveGymByCode(db, '444444'), throwsStateError);
    });
  });

  group('CoachRepository.addPlayer by the super admin', () {
    late FakeFirebaseFirestore db;
    late CoachRepository repo;

    setUp(() async {
      db = FakeFirebaseFirestore();
      final auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'sa', email: 'sa@nexus.com'),
      );
      await db.collection('users').doc('sa').set({'role': 'super_admin'});
      await db.collection('gyms').doc('A').set({'name': 'A', 'gymCode': 'A'});
      await db.collection('gyms').doc('B').set({'name': 'B', 'gymCode': 'B'});
      await db
          .collection('users')
          .doc('coachB')
          .set({'role': 'coach', 'gymId': 'B'});
      repo = CoachRepository(firestore: db, auth: auth);
    });

    test('needs the target club — never falls back to a gym of its own',
        () async {
      await expectLater(repo.addPlayer(_input()), throwsException);
      await expectLater(
          repo.addPlayer(_input(gymCode: 'nope')), throwsException);
    });

    test("won't link the player to a coach from another club", () async {
      await expectLater(
        repo.addPlayer(_input(gymCode: 'A', coachUid: 'coachB')),
        throwsA(predicate((e) => '$e'.contains('does not belong'))),
      );
      final users = await db.collection('users').get();
      expect(users.docs.where((d) => d.data()['role'] == 'player'), isEmpty);
    });
  });
}
