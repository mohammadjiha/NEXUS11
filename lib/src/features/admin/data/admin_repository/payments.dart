part of '../admin_repository.dart';

mixin _Payments on _AdminRepositoryBase {
  /// Real-time stream of all payments for the gym using a single
  /// collectionGroup query — replaces the old N+1 getAllPayments() approach.
  ///
  /// Requires payment documents to carry a `gymId` field. Documents written
  /// before this change won't have `gymId` and therefore won't appear here;
  /// use the one-time migration helper or rely on addPaymentRecord going
  /// forward which always writes the field.
  ///
  /// NOTE: intentionally NOT capped with .limit(). admin_finance_view.dart
  /// computes every financial figure (total/filtered revenue, per-plan
  /// breakdown, monthly series for the PDF, CSV export) by folding over the
  /// FULL list this stream emits, and it offers an "all periods" filter. A
  /// previous .limit(500) here silently dropped the oldest payments once a
  /// gym passed 500 lifetime records (descending order keeps only the newest
  /// 500), under-reporting revenue with an error that grew over time. The cap
  /// is removed so totals stay exact; the collectionGroup query is already
  /// scoped to a single gym via the gymId equality filter, so the read volume
  /// is bounded by that one gym's payment history.
  Stream<List<PaymentRecord>> getPaymentsStream(String gymId) {
    return _firestore
        .collectionGroup('payments')
        .where('gymId', isEqualTo: gymId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs.map(PaymentRecord.fromFirestoreGroup).toList(),
        );
  }

  /// Delete a single payment record for a player and adjust user totals —
  /// only when it was paid towards the current period (an older period's
  /// payment leaves today's amounts alone). If no payments remain after
  /// deletion, clears the subscription fields too.
  Future<void> deletePaymentRecord(String uid, String paymentId) async {
    await deletePaymentAndRebalance(_firestore, uid, paymentId);
    final gymId = (await _firestore.collection('users').doc(uid).get())
        .data()?['gymId'] as String?;
    await mirrorFinanceToMember(_firestore, gymId: gymId ?? '', uid: uid);
  }

  /// Stream of payment records for a single player (used in admin detail sheet).
  Stream<List<PaymentRecord>> getPlayerPaymentsStream(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('payments')
        .orderBy('paymentDate', descending: true)
        .snapshots()
        .map((snap) {
          // Parse each doc defensively: one legacy/corrupt payment record (missing
          // or wrong-typed field) must not throw and collapse the ENTIRE list —
          // which would blank out the payment history in both the admin and super
          // admin sheets. Skip the bad doc, keep the rest. Same fail-soft pattern
          // as getMembers / coach_monitoring_provider (B2/B6).
          final records = <PaymentRecord>[];
          for (final doc in snap.docs) {
            try {
              records.add(PaymentRecord.fromFirestore(doc, '', uid));
            } catch (caught) {
              logIgnoredError(caught, 'admin.payments');
              /* skip corrupt payment doc */
            }
          }
          return records;
        });
  }

  /// Record a new payment for a player.
  /// Writes to users/{uid}/payments (with gymId + playerName for collectionGroup
  /// queries) AND updates amountPaid/amountRemaining — all in one transaction,
  /// from the amounts on the account now (not the copy the screen opened with).
  Future<void> addPaymentRecord({
    required String playerUid,
    required String gymId,
    required String playerName,
    required double amount,
    required String planName,
    required String paymentMethod,
    required String registeredByUid,
    // Kept for callers; the stored amounts are what count.
    double currentAmountPaid = 0.0,
    double totalAmount = 0.0,
  }) async {
    final userRef = _firestore.collection('users').doc(playerUid);
    final paymentRef = userRef.collection('payments').doc();

    await _firestore.runTransaction((tx) async {
      final user = (await tx.get(userRef)).data() ?? const {};
      final newAmountPaid =
          ((user['amountPaid'] as num?)?.toDouble() ?? 0.0) + amount;
      final newRemaining = amountDue(
        total: (user['totalAmount'] as num?)?.toDouble() ?? 0.0,
        discount: (user['discountAmount'] as num?)?.toDouble() ?? 0.0,
        paid: newAmountPaid,
      );

      // 1. New payment document — includes gymId + playerName so it's
      //    visible in collectionGroup queries filtered by gym.
      tx.set(paymentRef, {
        'type': 'subscription',
        'planName': planName,
        'amount': amount,
        'amountRemaining': newRemaining,
        'paymentMethod': paymentMethod,
        'paymentDate': FieldValue.serverTimestamp(),
        'registeredBy': registeredByUid,
        // Fields required for collectionGroup filtering & display
        'gymId': gymId,
        'playerUid': playerUid,
        'playerName': playerName,
        if (user['subscriptionStart'] is Timestamp)
          'startDate': user['subscriptionStart'],
        'createdAt': FieldValue.serverTimestamp(),
      });

      // 2. Update player's running totals
      tx.update(userRef, {
        'amountPaid': newAmountPaid,
        'amountRemaining': newRemaining,
        'lastPaymentId': paymentRef.id,
        'updatedAt': FieldValue.serverTimestamp(),
        ...actorStamp(),
      });
    });
    await mirrorFinanceToMember(_firestore, gymId: gymId, uid: playerUid);
  }

  // ── Notifications ──────────────────────────────────────────────────────────
}
