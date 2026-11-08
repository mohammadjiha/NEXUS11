import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import 'actor_stamp.dart';

// ─────────────────────────────────────────────────────────────────────────────
// The money on a player's account, the same way from every screen.
//
// users/{uid} carries the CURRENT period: totalAmount (its price), the
// discountAmount off it, amountPaid towards it and amountRemaining. Every
// change to those writes a row in users/{uid}/payments — the ledger the
// owner's «المالية» screen adds up. A renewal carries any unpaid balance of
// the old period into the new totalAmount, so nothing owed is lost.
// ─────────────────────────────────────────────────────────────────────────────

/// What is still owed: price, less the discount, less what was paid. Never
/// below zero.
double amountDue({
  required double total,
  double discount = 0,
  required double paid,
}) {
  final due = total - discount - paid;
  return due < 0 ? 0.0 : due;
}

/// The payment's own date as the finance screen dates it.
DateTime? paymentDateOf(Map<String, dynamic> data) {
  final ts = data['paymentDate'] ?? data['createdAt'];
  return ts is Timestamp ? ts.toDate() : null;
}

/// Whether a payment belongs to the period the account is on now. A payment
/// from an earlier period (before a renewal) was already settled there, so
/// deleting it must not touch today's amounts.
bool isCurrentPeriodPayment(
  Map<String, dynamic> payment,
  Map<String, dynamic> user,
) {
  final userStart = user['subscriptionStart'];
  if (userStart is! Timestamp) return true;
  final payStart = payment['startDate'];
  if (payStart is Timestamp) {
    // Same period ⇔ same start day.
    final a = payStart.toDate(), b = userStart.toDate();
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
  final paidOn = paymentDateOf(payment);
  if (paidOn == null) return true;
  final s = userStart.toDate();
  return !paidOn.isBefore(DateTime(s.year, s.month, s.day));
}

/// Deletes one payment and takes it back off the player's current amounts —
/// only when it was paid towards the current period, and never below zero.
/// When it was the last payment left, the subscription is cleared.
Future<void> deletePaymentAndRebalance(
  FirebaseFirestore db,
  String uid,
  String paymentId,
) async {
  final userRef = db.collection('users').doc(uid);
  final paymentRef = userRef.collection('payments').doc(paymentId);

  // Queries can't run inside a client transaction — check remaining
  // payments up front. The critical race (double-delete decrementing
  // amountPaid twice) is handled inside the transaction below.
  final allPayments = await userRef.collection('payments').get();
  final noPaymentsLeft =
      allPayments.docs.where((d) => d.id != paymentId).isEmpty;

  await db.runTransaction((tx) async {
    final snap = await tx.get(paymentRef);
    if (!snap.exists) return; // already deleted by a concurrent operation
    final userSnap = await tx.get(userRef);
    final user = userSnap.data() ?? const <String, dynamic>{};
    final payment = snap.data() ?? const <String, dynamic>{};
    final amount = (payment['amount'] as num?)?.toDouble() ?? 0.0;

    tx.delete(paymentRef);

    if (noPaymentsLeft) {
      tx.update(userRef, {
        'amountPaid': 0.0,
        'amountRemaining': 0.0,
        'totalAmount': 0.0,
        'subscriptionPlan': FieldValue.delete(),
        'subscriptionStart': FieldValue.delete(),
        'subscriptionEnd': FieldValue.delete(),
        'isActive': false,
        'updatedAt': FieldValue.serverTimestamp(),
        ...actorStamp(),
      });
      return;
    }
    if (amount == 0 || !isCurrentPeriodPayment(payment, user)) return;

    final paid = (user['amountPaid'] as num?)?.toDouble() ?? 0.0;
    final newPaid = paid - amount < 0 ? 0.0 : paid - amount;
    tx.update(userRef, {
      'amountPaid': newPaid,
      'amountRemaining': amountDue(
        total: (user['totalAmount'] as num?)?.toDouble() ?? 0.0,
        discount: (user['discountAmount'] as num?)?.toDouble() ?? 0.0,
        paid: newPaid,
      ),
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    });
  });
}

/// The money fields of users/{uid}, copied onto gyms/{gymId}/members/{uid}
/// so both records say the same. Best-effort: an older player may have no
/// member record, and the users doc is the one every screen reads.
Future<void> mirrorFinanceToMember(
  FirebaseFirestore db, {
  required String gymId,
  required String uid,
}) async {
  if (gymId.isEmpty) return;
  try {
    final user = (await db.collection('users').doc(uid).get()).data();
    if (user == null) return;
    const keys = [
      'subscriptionPlan', 'subscriptionStart', 'subscriptionEnd',
      'totalAmount', 'discountAmount', 'amountPaid', 'amountRemaining',
      'paymentMethod',
    ];
    final fields = <String, dynamic>{
      for (final k in keys)
        k: user.containsKey(k) ? user[k] : FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await db
        .collection('gyms')
        .doc(gymId)
        .collection('members')
        .doc(uid)
        .update(fields);
  } catch (caught) {
    logIgnoredError(caught, 'core.payment_ledger');
    // No member record, or no right to write it — the users doc stands.
  }
}
