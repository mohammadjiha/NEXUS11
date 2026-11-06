part of '../admin_repository.dart';

mixin _PlayersAndCoaches on _AdminRepositoryBase {
  /// Real-time stream of all players in the gym.
  Stream<List<UserModel>> getPlayersStream(String gymId) {
    return _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .snapshots()
        .map(
          (snap) => snap.docs
              .where(
                (doc) => doc.data()['deleted'] != true,
              ) // filter soft-deleted
              .map((doc) {
                final data = doc.data();
                data['uid'] = doc.id;
                return UserModel.fromMap(data);
              })
              .toList(),
        );
  }

  /// The player's temporary password (users/{uid}/credentials/current), or
  /// null when none is stored.
  Future<String?> getTempPassword(String uid) async {
    final doc = await _firestore
        .collection('users')
        .doc(uid)
        .collection('credentials')
        .doc('current')
        .get();
    return doc.data()?['password'] as String?;
  }

  /// Real-time stream of all coaches in the gym.
  Stream<List<UserModel>> getCoachesStream(String gymId) {
    return _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'coach')
        .snapshots()
        .map(
          (snap) => snap.docs
              .where(
                (doc) => doc.data()['deleted'] != true,
              ) // filter soft-deleted (L2)
              .map((doc) {
                final data = doc.data();
                data['uid'] = doc.id;
                return UserModel.fromMap(data);
              })
              .toList(),
        );
  }

  // ── Player management ──────────────────────────────────────────────────────

  /// Suspend or reactivate a player.
  /// Writes to BOTH users/{uid} AND gyms/{gymId}/members/{uid} so both
  /// sources stay in sync.
  Future<void> updatePlayerStatus({
    required String gymId,
    required String uid,
    required bool isActive,
  }) async {
    final status = isActive ? 'active' : 'suspended';
    final batch = _firestore.batch();

    // 1. Top-level user document
    batch.update(_firestore.collection('users').doc(uid), {
      'isActive': isActive,
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    });

    // 2. Gym members subcollection
    batch.update(
      _firestore.collection('gyms').doc(gymId).collection('members').doc(uid),
      {'status': status, 'updatedAt': FieldValue.serverTimestamp()},
    );

    await batch.commit();
  }

  /// Change a member's role.
  /// Syncs the role to ALL THREE places it is stored — users/{uid}.role,
  /// gyms/{gymId}/members/{uid}.role AND gyms/{gymId}/memberEmails/{email}.role
  /// — so no copy goes stale (M3). memberEmails.role in particular backs
  /// firestore.rules' roleMatchesInvite(), so a stale value there could reject
  /// a legitimate re-join later.
  ///
  /// If the change REMOVES a coaching role (coach → something else), it also
  /// clears the now-dangling coach assignment from every player who had this
  /// user as their coach (M2) — the same fan-out updateCoachInfo() uses for
  /// renames, so no player is left pointing at a non-coach.
  Future<void> updateMemberRole({
    required String gymId,
    required String uid,
    required String role,
  }) async {
    // Need the email to locate the memberEmails doc (keyed by normalized
    // email) and the old role to know whether we're removing a coach.
    final userSnap = await _firestore.collection('users').doc(uid).get();
    final email =
        (userSnap.data()?['email'] as String?)?.trim().toLowerCase() ?? '';
    final wasCoach = (userSnap.data()?['role'] as String?) == 'coach';

    final batch = _firestore.batch();

    // 1. Top-level user document
    batch.update(_firestore.collection('users').doc(uid), {
      'role': role,
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    });

    // 2. Gym members subcollection
    batch.update(
      _firestore.collection('gyms').doc(gymId).collection('members').doc(uid),
      {'role': role, 'updatedAt': FieldValue.serverTimestamp()},
    );

    // 3. memberEmails allow-list (M3). merge:true so a missing/legacy entry
    //    self-heals instead of failing the whole update.
    if (email.isNotEmpty) {
      batch.set(
        _firestore
            .collection('gyms')
            .doc(gymId)
            .collection('memberEmails')
            .doc(email),
        {'role': role, 'updatedAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
    }

    await batch.commit();

    // 4. (M2) No longer a coach → clear the dangling assignment everywhere.
    if (wasCoach && role != 'coach') {
      await _clearCoachAssignment(gymId: gymId, coachUid: uid);
    }
  }

  /// Clears assignedCoachUid/assignedCoachName from every player in [gymId]
  /// whose coach is [coachUid], on BOTH users/{uid} and the members mirror.
  /// Chunked to respect Firestore's 500-op batch limit (2 writes per player),
  /// mirroring updateCoachInfo()'s rename fan-out.
  Future<void> _clearCoachAssignment({
    required String gymId,
    required String coachUid,
  }) async {
    final playersSnap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('assignedCoachUid', isEqualTo: coachUid)
        .get();
    if (playersSnap.docs.isEmpty) return;

    const chunkSize = 200; // 2 ops/player → ≤400 ops per batch
    for (var i = 0; i < playersSnap.docs.length; i += chunkSize) {
      final batch = _firestore.batch();
      for (final doc in playersSnap.docs.skip(i).take(chunkSize)) {
        batch.update(doc.reference, {
          'assignedCoachUid': FieldValue.delete(),
          'assignedCoachName': FieldValue.delete(),
          'updatedAt': FieldValue.serverTimestamp(),
          ...actorStamp(),
        });
        batch.set(
          _firestore
              .collection('gyms')
              .doc(gymId)
              .collection('members')
              .doc(doc.id),
          {
            'assignedCoachUid': FieldValue.delete(),
            'assignedCoachName': FieldValue.delete(),
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }
      await batch.commit();
    }
  }

  /// Assign a coach to a player.
  /// Syncs to BOTH users/{playerUid} AND gyms/{gymId}/members/{playerUid}.
  Future<void> assignCoachToPlayer({
    required String playerUid,
    required String coachUid,
    required String coachName,
    required String gymId,
  }) async {
    final batch = _firestore.batch();
    final update = {
      'assignedCoachUid': coachUid,
      'assignedCoachName': coachName,
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    };
    batch.update(_firestore.collection('users').doc(playerUid), update);
    batch.update(
      _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(playerUid),
      update,
    );
    await batch.commit();
  }

  /// Remove coach assignment from a player.
  /// Syncs to BOTH users/{playerUid} AND gyms/{gymId}/members/{playerUid}.
  Future<void> removeCoachFromPlayer({
    required String playerUid,
    required String gymId,
  }) async {
    final batch = _firestore.batch();
    final update = {
      'assignedCoachUid': FieldValue.delete(),
      'assignedCoachName': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    };
    batch.update(_firestore.collection('users').doc(playerUid), update);
    batch.update(
      _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(playerUid),
      update,
    );
    await batch.commit();
  }

  /// Update a player's subscription details.
  /// A change to the money also writes one ledger row (the new money, or an
  /// 'adjustment' when the paid figure went down or only the price moved), so
  /// the Finance screen and the player's amounts never drift apart.
  Future<void> updatePlayerSubscription({
    required String playerUid,
    required String plan,
    required DateTime startDate,
    required DateTime endDate,
    required double totalAmount,
    required double amountPaid,
    required String paymentMethod,
    // Optional — needed to write the payment history entry
    String gymId = '',
    String playerName = '',
    String registeredByUid = '',
  }) async {
    final userRef = _firestore.collection('users').doc(playerUid);
    final existing = (await userRef.get()).data() ?? const {};
    final previousPaid =
        (existing['amountPaid'] as num?)?.toDouble() ?? 0.0;
    final previousTotal =
        (existing['totalAmount'] as num?)?.toDouble() ?? 0.0;
    final previousRemaining =
        (existing['amountRemaining'] as num?)?.toDouble() ?? 0.0;
    final discount = (existing['discountAmount'] as num?)?.toDouble() ?? 0.0;
    final paidDelta = amountPaid - previousPaid;
    final remaining =
        amountDue(total: totalAmount, discount: discount, paid: amountPaid);
    final moneyChanged = paidDelta != 0 ||
        totalAmount != previousTotal ||
        remaining != previousRemaining;
    final resolvedGymId =
        gymId.isNotEmpty ? gymId : (existing['gymId'] as String? ?? '');
    final actorUid = registeredByUid.isNotEmpty
        ? registeredByUid
        : (FirebaseAuth.instance.currentUser?.uid ?? '');

    final batch = _firestore.batch();
    final paymentRef = userRef.collection('payments').doc();

    // 1. Update the user's subscription fields. The end is the last second
    // of its day (see subscription_dates.dart) — a picked date is midnight.
    batch.update(userRef, {
      'subscriptionPlan': plan,
      'subscriptionStart': Timestamp.fromDate(startDate),
      'subscriptionEnd': subscriptionEndTimestamp(endDate),
      'totalAmount': totalAmount,
      'amountPaid': amountPaid,
      'amountRemaining': remaining,
      'paymentMethod': paymentMethod,
      'isActive': true,
      if (moneyChanged) 'lastPaymentId': paymentRef.id,
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    });

    // 2. The ledger row — only when the money moved. Plan / date edits alone
    //    write nothing.
    if (moneyChanged) {
      batch.set(paymentRef, {
        'type': paidDelta > 0 ? 'subscription' : 'adjustment',
        'planName': plan,
        'amount': paidDelta, // delta only — not the total cumulative paid
        'totalAmount': totalAmount,
        'discountAmount': discount,
        'amountRemaining': remaining,
        'paymentMethod': paymentMethod,
        'paymentDate': FieldValue.serverTimestamp(),
        'startDate': Timestamp.fromDate(startDate),
        'endDate': subscriptionEndTimestamp(endDate),
        'durationDays': endDate.difference(startDate).inDays,
        'registeredBy': actorUid,
        'gymId': resolvedGymId,
        'playerUid': playerUid,
        'playerName': playerName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
    await mirrorFinanceToMember(
        _firestore, gymId: resolvedGymId, uid: playerUid);
  }

  // ── Payments ───────────────────────────────────────────────────────────────
}
