part of '../admin_repository.dart';

mixin _GymAndMembers on _AdminRepositoryBase {
  // ── Gym Settings ──────────────────────────────────────────────────────────

  /// Reads the gym document fields shown in Gym Settings.
  Future<Map<String, dynamic>> getGymSettings(String gymId) async {
    final doc = await _firestore.collection('gyms').doc(gymId).get();
    return doc.data() ?? {};
  }

  /// Updates editable gym fields (name, city, phone).
  Future<void> updateGymSettings({
    required String gymId,
    required String gymName,
    required String gymCity,
    String phone = '',
    String address = '',
  }) async {
    await _firestore.collection('gyms').doc(gymId).update({
      'gymName': gymName.trim(),
      'gymCity': gymCity.trim(),
      'phone': phone.trim().isEmpty ? '' : normalizePhone(phone.trim()),
      'address': address.trim(),
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    });
  }

  // ── Invite management ──────────────────────────────────────────────────────

  /// Real-time stream of all invited emails for the gym.
  Stream<List<Map<String, dynamic>>> getMemberEmailsStream(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('memberEmails')
        .orderBy('addedAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) {
            final data = d.data();
            data['email'] = d.id; // doc id IS the email
            return data;
          }).toList(),
        );
  }

  /// Removes an invite entry (revokes access for unsigned-up users).
  Future<void> removeInvite({
    required String gymId,
    required String email,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('memberEmails')
        .doc(email.trim().toLowerCase())
        .delete();
  }

  // ── Invitation ────────────────────────────────────────────────────────────

  /// Adds a pre-registration entry so the user can sign up.
  /// Writes to gyms/{gymId}/memberEmails/{email} — the auth gate checked on login.
  Future<void> inviteMember({
    required String gymId,
    required String email,
    required String role,
    String? firstName,
    String? lastName,
    String? phone,
    String? notes,
    required String addedByUid,
  }) async {
    await assertGymRoomFor(gymId, role, db: _firestore);
    final normalizedEmail = email.trim().toLowerCase();
    final batch = _firestore.batch();

    final emailRef = _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('memberEmails')
        .doc(normalizedEmail);

    batch.set(emailRef, {
      'role': role,
      'status': 'active',
      'firstName': firstName?.trim() ?? '',
      'lastName': lastName?.trim() ?? '',
      'phone': (phone == null || phone.trim().isEmpty)
          ? ''
          : normalizePhone(phone.trim()),
      'notes': notes?.trim() ?? '',
      'addedBy': addedByUid,
      'addedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    await batch.commit();
  }

  // ── Coach management ──────────────────────────────────────────────────────

  /// Update a coach's basic profile fields.
  Future<void> updateCoachInfo({
    required String gymId,
    required String coachUid,
    required String firstName,
    required String lastName,
    required String phone,
  }) async {
    final displayName = '${firstName.trim()} ${lastName.trim()}'.trim();

    // Read the coach's CURRENT doc first — needed to know the OLD phone (so
    // its stale accountRecovery entry can be cleaned up) and the coach's
    // email (to carry into the new entry). Without this step, editing a
    // coach's phone here silently left phone-based password recovery
    // pointing at nothing / the old number forever.
    final coachSnap = await _firestore.collection('users').doc(coachUid).get();
    final coachData = coachSnap.data();
    final coachEmail =
        (coachData?['email'] as String?)?.trim().toLowerCase() ?? '';
    final oldPhone = (coachData?['phone'] as String?)?.trim();

    final newPhone = phone.trim();
    final normalizedNewPhone = newPhone.isEmpty
        ? ''
        : normalizePhone(newPhone);
    final newRecoveryKey = newPhone.isEmpty
        ? null
        : phoneKey(normalizedNewPhone);
    final oldRecoveryKey = (oldPhone == null || oldPhone.isEmpty)
        ? null
        : phoneKey(normalizePhone(oldPhone));

    // Guard against silently stealing someone else's recovery mapping.
    if (newRecoveryKey != null && newRecoveryKey != oldRecoveryKey) {
      final existing = await _firestore
          .collection('accountRecovery')
          .doc(newRecoveryKey)
          .get();
      if (existing.exists && existing.data()?['uid'] != coachUid) {
        throw Exception(
          'This phone number is already registered to another account.',
        );
      }
    }

    // 3. Fan-out: find all players assigned to this coach and update their
    //    denormalized assignedCoachName field so every screen stays in sync.
    final playersSnap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('assignedCoachUid', isEqualTo: coachUid)
        .get();

    // Firestore batches are limited to 500 ops — chunk if needed.
    const chunkSize = 490;
    final allDocs = playersSnap.docs;

    Future<void> commitChunk(List<QueryDocumentSnapshot> docs) async {
      final b = _firestore.batch();
      for (final doc in docs) {
        b.update(doc.reference, {
          'assignedCoachName': displayName,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
      await b.commit();
    }

    // Main batch: coach doc + gym member doc + accountRecovery sync
    final batch = _firestore.batch();

    // 1. Top-level user doc
    batch.update(_firestore.collection('users').doc(coachUid), {
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'phone': normalizedNewPhone,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    // 2. Gym members subcollection
    batch.update(
      _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(coachUid),
      {
        'displayName': displayName,
        'phone': normalizedNewPhone,
        'updatedAt': FieldValue.serverTimestamp(),
      },
    );

    // 3. accountRecovery/{phoneKey} — keep phone-based password reset in
    // sync with the coach's real current phone. Delete the stale old-phone
    // entry (if the number changed) and write/refresh the new one.
    if (oldRecoveryKey != null && oldRecoveryKey != newRecoveryKey) {
      batch.delete(
        _firestore.collection('accountRecovery').doc(oldRecoveryKey),
      );
    }
    if (newRecoveryKey != null) {
      batch.set(
        _firestore.collection('accountRecovery').doc(newRecoveryKey),
        {
          'uid': coachUid,
          'email': coachEmail,
          'phone': normalizedNewPhone,
          'gymId': gymId,
          'role': 'coach',
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    await batch.commit();

    // 4. Fan-out player docs in chunks
    for (var i = 0; i < allDocs.length; i += chunkSize) {
      final chunk = allDocs.sublist(
        i,
        (i + chunkSize).clamp(0, allDocs.length),
      );
      await commitChunk(chunk);
    }
  }

  // ── Players / Coaches ─────────────────────────────────────────────────────
}
