part of '../admin_repository.dart';

mixin _ClubOperations on _AdminRepositoryBase {
  Stream<List<Map<String, dynamic>>> getExpensesStream(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('expenses')
        .orderBy('date', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  Future<void> addExpense({
    required String gymId,
    required String category,
    required String description,
    required double amount,
    required DateTime date,
    required String addedByUid,
  }) async {
    await _firestore.collection('gyms').doc(gymId).collection('expenses').add({
      'gymId': gymId,
      'category': category,
      'description': description.trim(),
      'amount': amount,
      'date': Timestamp.fromDate(date),
      'addedBy': addedByUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> deleteExpense({
    required String gymId,
    required String expenseId,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('expenses')
        .doc(expenseId)
        .delete();
  }

  // ── Delete Player ──────────────────────────────────────────────────────────

  /// Permanently deletes a player everywhere, via the `deletePlayerAccount`
  /// Cloud Function (Admin SDK).
  ///
  /// This used to run entirely client-side as a batch (soft-delete marker +
  /// memberEmails + members) followed by a SEPARATE `userRef.delete()`. That
  /// had three problems the client SDK simply can't fix on its own:
  ///   • Not atomic — if the second delete threw, the account was left
  ///     half-deleted (`deleted:true` but the doc still present, membership
  ///     already gone).
  ///   • Orphaned data — deleting a document does NOT delete its
  ///     subcollections, so users/{uid}/payments, /credentials, /notifications
  ///     etc. were left behind, and orphaned payments kept counting toward gym
  ///     revenue through the collectionGroup('payments') query.
  ///   • Left accountRecovery/{phoneKey} pointing at a now-deleted uid, which
  ///     silently broke phone-based recovery for the next player to reuse that
  ///     number (importPlayer's conflict guard skips a mismatched uid), and
  ///     never freed the Firebase Auth account/email.
  ///
  /// The Cloud Function does a server-side recursiveDelete of the user doc and
  /// all subcollections, removes the allow-list + member link, deletes the
  /// accountRecovery entry only when it still points at this uid, and deletes
  /// the Auth account — all in one operation.
  Future<void> deletePlayer({
    required String gymId,
    required String playerUid,
    required String playerEmail,
  }) async {
    final callable = FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).httpsCallable('deletePlayerAccount');
    await callable.call<dynamic>(<String, dynamic>{
      'gymId': gymId,
      'playerUid': playerUid,
      'playerEmail': playerEmail,
      // Keep the row, free the identity.
      //
      // recursiveDelete took the member out of the Excel export and took
      // their payments with them — money the gym actually received and still
      // has to account for. The document stays, marked deleted and inactive,
      // which every member query in this file and in coach_repository already
      // filters on.
      //
      // The half that matters is unchanged: the Auth account and the
      // accountRecovery entry are still purged, so the person cannot sign in
      // and their email and phone are released. Leaving those was what made a
      // returning member impossible to re-add — addPlayer refuses a number
      // that still has a recovery record, and said only "this phone number is
      // already registered".
      'softDelete': true,
    });
  }

  // ── Subscription Plans ─────────────────────────────────────────────────────

  Stream<List<Map<String, dynamic>>> getSubscriptionPlansStream(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('plans')
        .orderBy('createdAt', descending: false)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  Future<void> addSubscriptionPlan({
    required String gymId,
    required String name,
    required int durationDays,
    required double price,
  }) async {
    await _firestore.collection('gyms').doc(gymId).collection('plans').add({
      'name': name.trim(),
      'durationDays': durationDays,
      'price': price,
      'isActive': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateSubscriptionPlan({
    required String gymId,
    required String planId,
    required String name,
    required int durationDays,
    required double price,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('plans')
        .doc(planId)
        .update({
          'name': name.trim(),
          'durationDays': durationDays,
          'price': price,
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  Future<void> deleteSubscriptionPlan({
    required String gymId,
    required String planId,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('plans')
        .doc(planId)
        .delete();
  }

  // ── Check-in ───────────────────────────────────────────────────────────────

  Future<void> checkInPlayer({
    required String gymId,
    required String playerUid,
    required String playerName,
    required String addedByUid,
  }) async {
    final now = DateTime.now();
    final dateKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    // Prevent duplicate check-in on same day
    final existing = await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('checkins')
        .where('playerUid', isEqualTo: playerUid)
        .where('dateKey', isEqualTo: dateKey)
        .limit(1)
        .get();

    if (existing.docs.isNotEmpty) return; // already checked in today

    await _firestore.collection('gyms').doc(gymId).collection('checkins').add({
      'playerUid': playerUid,
      'playerName': playerName,
      'timestamp': FieldValue.serverTimestamp(),
      'checkedInAt': DateTime.now()
          .toIso8601String(), // ISO string for log display
      'dateKey': dateKey,
      'addedBy': addedByUid,
    });
  }

  Stream<List<Map<String, dynamic>>> getTodayCheckInsStream(String gymId) {
    final now = DateTime.now();
    final dateKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('checkins')
        .where('dateKey', isEqualTo: dateKey)
        // No .orderBy() — sort in memory to avoid requiring a composite index.
        // A single-field `where` query needs no index in Firestore.
        .snapshots()
        .map((snap) {
          final docs = snap.docs.map((d) => {...d.data(), 'id': d.id}).toList();
          // Sort chronologically using the ISO checkedInAt string (or dateKey as fallback)
          docs.sort((a, b) {
            final ta = a['checkedInAt'] as String? ?? '';
            final tb = b['checkedInAt'] as String? ?? '';
            return ta.compareTo(tb);
          });
          return docs;
        });
  }

  /// All check-in records for a single player, newest first.
  ///
  /// Uses a single-field `where('playerUid')` query so Firestore needs NO
  /// composite index. A player has at most one check-in per day (enforced in
  /// [checkInPlayer]), so this list stays small; the caller filters it by
  /// date range in memory. Each record carries `dateKey` (YYYY-MM-DD) and
  /// `checkedInAt` (ISO time string).
  Future<List<Map<String, dynamic>>> getPlayerCheckInHistory({
    required String gymId,
    required String playerUid,
  }) async {
    final snap = await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('checkins')
        .where('playerUid', isEqualTo: playerUid)
        .get();
    final list = snap.docs.map((d) => {...d.data(), 'id': d.id}).toList();
    list.sort((a, b) {
      final ta = (a['checkedInAt'] as String?) ?? (a['dateKey'] as String? ?? '');
      final tb = (b['checkedInAt'] as String?) ?? (b['dateKey'] as String? ?? '');
      return tb.compareTo(ta); // newest first
    });
    return list;
  }

  /// All gym check-ins between [fromKey] and [toKey] inclusive (both
  /// 'YYYY-MM-DD'). A range filter on a single field needs no composite index.
  /// Used by the gym-wide attendance report to aggregate per player.
  Future<List<Map<String, dynamic>>> getGymCheckInHistory({
    required String gymId,
    required String fromKey,
    required String toKey,
  }) async {
    final snap = await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('checkins')
        .where('dateKey', isGreaterThanOrEqualTo: fromKey)
        .where('dateKey', isLessThanOrEqualTo: toKey)
        .get();
    return snap.docs.map((d) => {...d.data(), 'id': d.id}).toList();
  }

  // ── Subscription Freeze ────────────────────────────────────────────────────

  /// Freeze a player's subscription: the end date moves out by [freezeDays]
  /// and the player is locked out until the freeze is lifted or runs out.
  /// [currentSubscriptionEnd] is no longer used — the end is read from the
  /// stored document inside a transaction (see SubscriptionFreezeService).
  Future<void> freezePlayerSubscription({
    required String gymId,
    required String playerUid,
    required int freezeDays,
    required String reason,
    DateTime? currentSubscriptionEnd,
  }) =>
      SubscriptionFreezeService.freeze(
        uid: playerUid,
        gymId: gymId,
        days: freezeDays,
        reason: reason,
        firestore: _firestore,
      );

  /// Lift a freeze now. Days of it not used come back off the end date.
  Future<void> unfreezePlayerSubscription({
    required String gymId,
    required String playerUid,
  }) =>
      SubscriptionFreezeService.unfreeze(
        uid: playerUid,
        gymId: gymId,
        firestore: _firestore,
      );

  // ── Add Coach (full — creates Firebase Auth account immediately) ──────────
}
