import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../user/data/user_repository.dart' show firestoreProvider;

final paymentRepositoryProvider = Provider<PaymentRepository>(
  (ref) => PaymentRepository(ref.watch(firestoreProvider)),
);

/// A player's own subscription payments in Firestore.
class PaymentRepository {
  PaymentRepository(this._db);

  final FirebaseFirestore _db;

  /// Records a paid subscription for [playerUid] and renews it from [start]
  /// to [end], in one batch: the payment record and the user document change
  /// together or not at all.
  Future<void> recordSubscriptionPayment({
    required String playerUid,
    required String planName,
    required double amount,
    required String paymentMethod,
    required String billingCycle,
    required DateTime start,
    required DateTime end,
  }) async {
    final batch = _db.batch();
    final payRef =
        _db.collection('users').doc(playerUid).collection('payments').doc();
    batch.set(payRef, {
      'type': 'subscription',
      'planName': planName,
      'amount': amount,
      'paymentMethod': paymentMethod,
      'billingCycle': billingCycle,
      'paymentDate': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(_db.collection('users').doc(playerUid), {
      'subscriptionPlan': planName,
      'subscriptionStart': Timestamp.fromDate(start),
      'subscriptionEnd': Timestamp.fromDate(end),
      'totalAmount': amount,
      'amountPaid': amount,
      'amountRemaining': 0.0,
      'paymentMethod': paymentMethod,
      'isActive': true,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  /// [uid]'s payments, newest first, each with its document id under 'id'.
  Stream<List<Map<String, dynamic>>> watchPayments(String uid) => _db
      .collection('users')
      .doc(uid)
      .collection('payments')
      .orderBy('paymentDate', descending: true)
      .snapshots()
      .map((snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList());
}
