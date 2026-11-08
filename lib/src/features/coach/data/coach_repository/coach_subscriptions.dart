part of '../coach_repository.dart';

/// Renewing, editing and paying for a player's subscription.
extension CoachSubscriptions on CoachRepository {
  Future<void> renewSubscription({
    required String uid,
    required DateTime startDate,
    required DateTime endDate,
    required double totalAmount,
    required double amountPaid,
    required double amountRemaining,
    required String planName,
    required String paymentMethod,
    String gymId = '',
    String coachUid = '',
    String playerName = '',
  }) async {
    final userRef = _firestore.collection('users').doc(uid);
    final previous = (await userRef.get()).data() ?? const {};
    // Whatever the old period still owes moves into the new one — a renewal
    // used to set amountRemaining from the new price alone, and the old
    // balance vanished without a trace.
    // Saving the same renewal again (a retry, a second tap) keeps the balance
    // it already carried instead of carrying it twice.
    final prevStart = previous['subscriptionStart'];
    final sameRenewal = prevStart is Timestamp &&
        _sameDay(prevStart.toDate(), startDate) &&
        previous.containsKey('carriedBalance');
    final carried = sameRenewal
        ? (previous['carriedBalance'] as num?)?.toDouble() ?? 0.0
        : (previous['amountRemaining'] as num?)?.toDouble() ?? 0.0;
    final newTotal = totalAmount + (carried > 0 ? carried : 0.0);
    final remaining = amountDue(total: newTotal, paid: amountPaid);
    final registeredBy = coachUid.isNotEmpty
        ? coachUid
        : (_auth.currentUser?.uid ?? '');
    final resolvedGymId = gymId.isNotEmpty
        ? gymId
        : (previous['gymId'] as String? ?? '');

    final batch = _firestore.batch();
    final paymentRef = userRef.collection('payments').doc();

    // SET (not increment) — renew replaces the current subscription
    batch.update(userRef, {
      'subscriptionPlan': planName,
      'subscriptionStart': Timestamp.fromDate(startDate),
      'subscriptionEnd': subscriptionEndTimestamp(endDate),
      'totalAmount': newTotal,
      'carriedBalance': carried > 0 ? carried : 0.0,
      // The old period's discount doesn't apply to the new price.
      'discountAmount': 0.0,
      'amountPaid': amountPaid,
      'amountRemaining': remaining,
      // Keep the user doc's paymentMethod in sync, matching editSubscription.
      'paymentMethod': paymentMethod,
      'isActive': true,
      'lastPaymentId': paymentRef.id,
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    });

    // The renewal's ledger row. With nothing paid it is a 0 JD row — kept
    // as the record of who renewed, and left out of the finance lists.
    batch.set(paymentRef, {
      'type': 'renewal',
      'planName': planName,
      'amount': amountPaid,
      'totalAmount': totalAmount,
      'carriedBalance': carried > 0 ? carried : 0.0,
      'discountAmount': 0.0,
      'amountRemaining': remaining,
      'paymentMethod': paymentMethod,
      'paymentDate': FieldValue.serverTimestamp(),
      'startDate': Timestamp.fromDate(startDate),
      'endDate': subscriptionEndTimestamp(endDate),
      'durationDays': endDate.difference(startDate).inDays,
      'playerUid': uid,
      if (playerName.isNotEmpty) 'playerName': playerName,
      'gymId': resolvedGymId,
      'registeredBy': registeredBy,
      'createdAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
    await mirrorFinanceToMember(_firestore, gymId: resolvedGymId, uid: uid);
  }

  Stream<List<PaymentRecord>> getPaymentHistory(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('payments')
        .orderBy('paymentDate', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => PaymentRecord.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Admin/owner only (firestore.rules) — a coach can't take money back off
  /// the books.
  Future<void> deletePaymentRecord(String uid, String paymentId) =>
      deletePaymentAndRebalance(_firestore, uid, paymentId);

  /// Edit an existing subscription in-place (SET, not increment).
  /// A change to the money writes one ledger row: the new money when more
  /// was paid, otherwise an 'adjustment' (negative when the paid figure was
  /// corrected down). Date/plan-only edits write nothing.
  Future<void> editSubscription({
    required String uid,
    required DateTime startDate,
    required DateTime endDate,
    required double totalAmount,
    required double amountPaid,
    required String planName,
    required String paymentMethod,
    String gymId = '',
    String coachUid = '',
    String playerName = '',
  }) async {
    final userRef = _firestore.collection('users').doc(uid);
    final data = (await userRef.get()).data() ?? const {};
    final previousPaid = (data['amountPaid'] as num?)?.toDouble() ?? 0.0;
    final previousTotal = (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
    final previousRemaining =
        (data['amountRemaining'] as num?)?.toDouble() ?? 0.0;
    final paidDelta = amountPaid - previousPaid;
    final remaining = amountDue(
      total: totalAmount,
      discount: (data['discountAmount'] as num?)?.toDouble() ?? 0.0,
      paid: amountPaid,
    );
    final moneyChanged = paidDelta != 0 ||
        totalAmount != previousTotal ||
        remaining != previousRemaining;
    final resolvedGymId =
        gymId.isNotEmpty ? gymId : (data['gymId'] as String? ?? '');

    final batch = _firestore.batch();
    final paymentRef = userRef.collection('payments').doc();

    // 1. SET subscription fields (replace, not increment)
    batch.update(userRef, {
      'subscriptionPlan': planName,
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

    // 2. The ledger row for a change to the money
    if (moneyChanged) {
      batch.set(paymentRef, {
        'type': paidDelta > 0 ? 'payment_update' : 'adjustment',
        'planName': planName,
        'amount': paidDelta,
        'totalAmount': totalAmount,
        'discountAmount': (data['discountAmount'] as num?)?.toDouble() ?? 0.0,
        'amountRemaining': remaining,
        'paymentMethod': paymentMethod,
        'paymentDate': FieldValue.serverTimestamp(),
        'startDate': Timestamp.fromDate(startDate),
        'endDate': subscriptionEndTimestamp(endDate),
        'durationDays': endDate.difference(startDate).inDays,
        'gymId': resolvedGymId,
        'registeredBy':
            coachUid.isNotEmpty ? coachUid : (_auth.currentUser?.uid ?? ''),
        'playerUid': uid,
        if (playerName.isNotEmpty) 'playerName': playerName,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }

    await batch.commit();
    await mirrorFinanceToMember(_firestore, gymId: resolvedGymId, uid: uid);
  }
}
