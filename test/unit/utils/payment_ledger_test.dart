// The money on a player's account and the ledger behind it: what is owed,
// renewals carrying the old balance, corrections writing an 'adjustment',
// and deleting a payment from an earlier period.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/core/utils/payment_ledger.dart';
import 'package:nexus/src/features/admin/data/admin_repository.dart';
import 'package:nexus/src/features/coach/data/coach_repository.dart';

const _gym = 'g1';
const _uid = 'p1';

Future<void> _seed(
  FakeFirebaseFirestore db, {
  double total = 50,
  double paid = 20,
  double discount = 0,
  DateTime? start,
}) async {
  await db.collection('users').doc(_uid).set({
    'uid': _uid,
    'gymId': _gym,
    'role': 'player',
    'firstName': 'Ali',
    'lastName': 'Saleh',
    'totalAmount': total,
    'discountAmount': discount,
    'amountPaid': paid,
    'amountRemaining': amountDue(total: total, discount: discount, paid: paid),
    'subscriptionStart': Timestamp.fromDate(start ?? DateTime(2026, 9, 1)),
  });
  await db.collection('gyms').doc(_gym).collection('members').doc(_uid).set({
    'uid': _uid,
    'gymId': _gym,
  });
}

Future<Map<String, dynamic>> _user(FakeFirebaseFirestore db) async =>
    (await db.collection('users').doc(_uid).get()).data()!;

Future<List<Map<String, dynamic>>> _rows(FakeFirebaseFirestore db) async =>
    (await db.collection('users').doc(_uid).collection('payments').get())
        .docs
        .map((d) => {...d.data(), 'id': d.id})
        .toList();

void main() {
  test('amountDue: price less discount less paid, never below zero', () {
    expect(amountDue(total: 50, discount: 10, paid: 20), 20);
    expect(amountDue(total: 50, paid: 80), 0);
    expect(amountDue(total: 12.5, paid: 0), 12.5);
  });

  group('renewal', () {
    test('carries what the old period still owes into the new one', () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 20); // owes 30
      await CoachRepository(firestore: db, auth: MockFirebaseAuth())
          .renewSubscription(
        uid: _uid,
        startDate: DateTime(2026, 10, 1),
        endDate: DateTime(2026, 10, 31),
        totalAmount: 40,
        amountPaid: 40,
        amountRemaining: 0,
        planName: 'شهري',
        paymentMethod: 'cash',
        coachUid: 'coach',
      );
      final u = await _user(db);
      expect(u['totalAmount'], 70); // 40 new + 30 carried
      expect(u['carriedBalance'], 30);
      expect(u['amountRemaining'], 30); // the old 30 is still owed
      expect(u['discountAmount'], 0);
      final rows = await _rows(db);
      expect(rows.single['amount'], 40);
      expect(rows.single['gymId'], _gym);
      expect(u['lastPaymentId'], rows.single['id']);
    });
  });

  group('coach editSubscription', () {
    test('paid corrected down → a negative adjustment row', () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 30);
      await CoachRepository(firestore: db, auth: MockFirebaseAuth())
          .editSubscription(
        uid: _uid,
        startDate: DateTime(2026, 9, 1),
        endDate: DateTime(2026, 9, 30),
        totalAmount: 50,
        amountPaid: 10,
        planName: 'شهري',
        paymentMethod: 'cash',
        coachUid: 'coach',
      );
      final row = (await _rows(db)).single;
      expect(row['type'], 'adjustment');
      expect(row['amount'], -20);
      expect(row['gymId'], _gym);
      final u = await _user(db);
      expect(u['amountRemaining'], 40);
      expect(u['lastPaymentId'], row['id']);
    });

    test('dates/plan only → no row, no lastPaymentId', () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 30);
      await CoachRepository(firestore: db, auth: MockFirebaseAuth())
          .editSubscription(
        uid: _uid,
        startDate: DateTime(2026, 9, 2),
        endDate: DateTime(2026, 10, 2),
        totalAmount: 50,
        amountPaid: 30,
        planName: 'آخر',
        paymentMethod: 'cash',
        coachUid: 'coach',
      );
      expect(await _rows(db), isEmpty);
      expect((await _user(db)).containsKey('lastPaymentId'), isFalse);
    });

    test('keeps the discount off what is owed', () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 0, discount: 10);
      await CoachRepository(firestore: db, auth: MockFirebaseAuth())
          .editSubscription(
        uid: _uid,
        startDate: DateTime(2026, 9, 1),
        endDate: DateTime(2026, 9, 30),
        totalAmount: 50,
        amountPaid: 15,
        planName: 'شهري',
        paymentMethod: 'cash',
        coachUid: 'coach',
      );
      expect((await _user(db))['amountRemaining'], 25);
    });
  });

  group('admin', () {
    test('addPaymentRecord counts from the stored amounts, with discount',
        () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 20, discount: 10);
      await AdminRepository(firestore: db).addPaymentRecord(
        playerUid: _uid,
        gymId: _gym,
        playerName: 'Ali Saleh',
        amount: 5,
        planName: 'شهري',
        paymentMethod: 'Cash',
        registeredByUid: 'owner',
        // A stale copy from when the sheet opened — must not be used.
        currentAmountPaid: 0,
        totalAmount: 999,
      );
      final u = await _user(db);
      expect(u['amountPaid'], 25);
      expect(u['amountRemaining'], 15);
      final member = (await db
              .collection('gyms').doc(_gym).collection('members').doc(_uid)
              .get())
          .data()!;
      expect(member['amountPaid'], 25);
    });

    test('updatePlayerSubscription writes the gymId from the account',
        () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 20);
      await AdminRepository(firestore: db).updatePlayerSubscription(
        playerUid: _uid,
        plan: 'شهري',
        startDate: DateTime(2026, 9, 1),
        endDate: DateTime(2026, 9, 30),
        totalAmount: 50,
        amountPaid: 50,
        paymentMethod: 'cash',
        registeredByUid: 'owner',
      );
      final row = (await _rows(db)).single;
      expect(row['amount'], 30);
      expect(row['gymId'], _gym);
    });
  });

  group('deleting a payment', () {
    test('this period: taken off amountPaid, back onto what is owed',
        () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 30);
      final users = db.collection('users').doc(_uid).collection('payments');
      await users.doc('a').set({
        'amount': 10,
        'paymentDate': Timestamp.fromDate(DateTime(2026, 9, 5)),
      });
      await users.doc('b').set({
        'amount': 20,
        'paymentDate': Timestamp.fromDate(DateTime(2026, 9, 2)),
      });
      await deletePaymentAndRebalance(db, _uid, 'a');
      final u = await _user(db);
      expect(u['amountPaid'], 20);
      expect(u['amountRemaining'], 30);
    });

    test('an earlier period: today\'s amounts stay as they are', () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 50);
      final users = db.collection('users').doc(_uid).collection('payments');
      await users.doc('old').set({
        'amount': 40,
        'startDate': Timestamp.fromDate(DateTime(2026, 8, 1)),
      });
      await users.doc('now').set({
        'amount': 50,
        'startDate': Timestamp.fromDate(DateTime(2026, 9, 1)),
      });
      await deletePaymentAndRebalance(db, _uid, 'old');
      final u = await _user(db);
      expect(u['amountPaid'], 50);
      expect(u['amountRemaining'], 0);
    });

    test('never takes amountPaid below zero', () async {
      final db = FakeFirebaseFirestore();
      await _seed(db, total: 50, paid: 5);
      final users = db.collection('users').doc(_uid).collection('payments');
      await users.doc('a').set({'amount': 30});
      await users.doc('b').set({'amount': 5});
      await deletePaymentAndRebalance(db, _uid, 'a');
      final u = await _user(db);
      expect(u['amountPaid'], 0);
      expect(u['amountRemaining'], 50);
    });
  });
}
