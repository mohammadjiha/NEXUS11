part of '../admin_repository.dart';

mixin _CoachesAndImport on _AdminRepositoryBase {
  /// Creates a Firebase Auth account for the coach using a secondary Firebase
  /// App (so the admin stays signed in), then writes all Firestore docs atomically.
  /// Returns the new coach's UID.
  Future<String> addCoach({
    required String gymId,
    required String email,
    required String password,
    required String firstName,
    required String lastName,
    required String phone,
    required String addedByUid,
  }) async {
    await assertGymRoomFor(gymId, 'coach', db: _firestore);
    final normalizedEmail = email.trim().toLowerCase();
    final normalizedPhone = phone.trim().isEmpty
        ? ''
        : normalizePhone(phone.trim());
    final now = DateTime.now();

    // 1. Create Auth account via secondary app so admin stays signed in
    FirebaseApp secondaryApp = await Firebase.initializeApp(
      name: 'AddCoachApp_${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    late String newUid;
    try {
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      newUid = cred.user!.uid;
    } finally {
      await secondaryApp.delete();
    }

    // 2. Write all Firestore docs atomically
    final batch = _firestore.batch();

    // users/{uid}
    batch.set(_firestore.collection('users').doc(newUid), {
      'uid': newUid,
      'email': normalizedEmail,
      'role': 'coach',
      'gymId': gymId,
      'gymCode': gymId,
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'phone': normalizedPhone,
      'isActive': true,
      'emailVerified': true,
      'temporaryPasswordSet': true,
      'authProvider': 'password',
      'createdAt': Timestamp.fromDate(now),
      'updatedAt': Timestamp.fromDate(now),
    });

    // gyms/{gymId}/members/{uid}
    batch.set(
      _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(newUid),
      {
        'uid': newUid,
        'email': normalizedEmail,
        'role': 'coach',
        'gymId': gymId,
        'firstName': firstName.trim(),
        'lastName': lastName.trim(),
        'phone': normalizedPhone,
        'status': 'active',
        'joinedAt': Timestamp.fromDate(now),
      },
    );

    // gyms/{gymId}/memberEmails/{email}
    batch.set(
      _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('memberEmails')
          .doc(normalizedEmail),
      {
        'role': 'coach',
        'status': 'active',
        'firstName': firstName.trim(),
        'lastName': lastName.trim(),
        'phone': normalizedPhone,
        'addedBy': addedByUid,
        'addedAt': Timestamp.fromDate(now),
      },
      SetOptions(merge: true),
    );

    // Also patch registeredBy on the user doc
    batch.update(_firestore.collection('users').doc(newUid), {
      'registeredBy': addedByUid,
    });

    // accountRecovery/{phoneKey} — enables phone-based account recovery
    if (normalizedPhone.isNotEmpty) {
      final recoveryKey = phoneKey(normalizedPhone);
      batch.set(
        _firestore.collection('accountRecovery').doc(recoveryKey),
        {
          'uid': newUid,
          'email': normalizedEmail,
          'phone': normalizedPhone,
          'gymId': gymId,
          'role': 'coach',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    await batch.commit();
    return newUid;
  }
}
