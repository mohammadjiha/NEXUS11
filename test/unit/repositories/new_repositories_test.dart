// Tests for the repositories the screens now go through instead of calling
// Firestore themselves: payments, smart workout, kitchens and the super
// admin console.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/src/features/meal_vendors/data/meal_vendor_repository.dart';
import 'package:nexus/src/features/meal_vendors/domain/models/meal_vendor_models.dart';
import 'package:nexus/src/features/payment/data/payment_repository.dart';
import 'package:nexus/src/features/smart_workout/data/smart_workout_repository.dart';
import 'package:nexus/src/features/super_admin/data/super_admin_repository.dart';

void main() {
  late FakeFirebaseFirestore db;

  setUp(() => db = FakeFirebaseFirestore());

  // ── PaymentRepository ─────────────────────────────────────────────────────

  group('PaymentRepository', () {
    late PaymentRepository repo;

    setUp(() async {
      repo = PaymentRepository(db);
      await db.collection('users').doc('p1').set({'role': 'player'});
    });

    test('recordSubscriptionPayment writes the payment and renews the user',
        () async {
      final start = DateTime(2026, 1, 1);
      final end = DateTime(2026, 2, 1);
      await repo.recordSubscriptionPayment(
        playerUid: 'p1',
        planName: 'Monthly',
        amount: 30,
        paymentMethod: 'cash',
        billingCycle: 'monthly',
        start: start,
        end: end,
      );

      final user = (await db.collection('users').doc('p1').get()).data()!;
      expect(user['subscriptionPlan'], 'Monthly');
      expect((user['subscriptionEnd'] as Timestamp).toDate(), end);
      expect(user['amountPaid'], 30);
      expect(user['amountRemaining'], 0.0);
      expect(user['isActive'], isTrue);

      final pays =
          await db.collection('users').doc('p1').collection('payments').get();
      expect(pays.docs, hasLength(1));
      expect(pays.docs.single.data()['amount'], 30);
      expect(pays.docs.single.data()['type'], 'subscription');
    });

    test('watchPayments returns each payment with its id', () async {
      final ref = db.collection('users').doc('p1').collection('payments');
      await ref.doc('a').set({'amount': 10, 'paymentDate': Timestamp.now()});
      final list = await repo.watchPayments('p1').first;
      expect(list.single['id'], 'a');
      expect(list.single['amount'], 10);
    });
  });

  // ── SmartWorkoutRepository ────────────────────────────────────────────────

  group('SmartWorkoutRepository', () {
    late SmartWorkoutRepository repo;
    CollectionReference<Map<String, dynamic>> suggestions() =>
        db.collection('users').doc('p1').collection('planSuggestions');

    setUp(() async {
      repo = SmartWorkoutRepository(db);
      await suggestions().doc('s1').set({
        'kind': 'weight_up',
        'exercise': 'Bench',
        'status': 'pending',
        'target': 'self',
      });
      await suggestions().doc('s2').set({
        'kind': 'muscle_lighten',
        'exercise': 'chest',
        'status': 'approved',
      });
    });

    test('watchPendingSuggestions returns only pending ones', () async {
      final list = await repo.watchPendingSuggestions('p1').first;
      expect(list.map((s) => s.id), ['s1']);
      expect(list.single.exercise, 'Bench');
    });

    test('watchApprovedMuscleLightening returns approved lightening', () async {
      final list = await repo.watchApprovedMuscleLightening('p1').first;
      expect(list.map((s) => s.id), ['s2']);
      expect(list.single.isMuscle, isTrue);
    });

    test('decideSuggestion records the decision', () async {
      await repo.decideSuggestion(
        playerId: 'p1',
        suggestionId: 's1',
        status: 'approved',
        decidedBy: 'coach1',
        applied: {'weight': 62.5},
      );
      final d = (await suggestions().doc('s1').get()).data()!;
      expect(d['status'], 'approved');
      expect(d['decidedBy'], 'coach1');
      expect(d['applied'], {'weight': 62.5});
      expect(d['decidedAt'], isNotNull);
    });

    test('saveQuickLogTemplate adds a template', () async {
      await repo.saveQuickLogTemplate('p1', {'name': 'Push'});
      final t =
          await db.collection('users').doc('p1').collection('templates').get();
      expect(t.docs.single.data()['name'], 'Push');
    });
  });

  // ── MealVendorRepository ──────────────────────────────────────────────────

  group('MealVendorRepository', () {
    late MealVendorRepository repo;

    setUp(() async {
      repo = MealVendorRepository(db);
      await db.collection('vendors').doc('v1').set({
        'name': 'Fit Kitchen',
        'status': 'active',
        'code': 'FIT1',
      });
      await db.collection('vendors').doc('v2').set({
        'name': 'New Kitchen',
        'status': 'pending_review',
      });
    });

    test('watchVendor and getVendor map the document, null when missing',
        () async {
      expect((await repo.watchVendor('v1').first)!.name, 'Fit Kitchen');
      expect((await repo.getVendor('v1'))!.id, 'v1');
      expect(await repo.getVendor('nope'), isNull);
    });

    test('watchVendorsByStatus filters on status', () async {
      final list =
          await repo.watchVendorsByStatus(const ['pending_review']).first;
      expect(list.map((v) => v.id), ['v2']);
    });

    test('updateVendor writes the fields', () async {
      await repo.updateVendor('v2', {'status': 'active'});
      final d = (await db.collection('vendors').doc('v2').get()).data()!;
      expect(d['status'], 'active');
    });

    test('products: add, filter active, count and update', () async {
      final id = await repo.addProduct(
          {'vendorId': 'v1', 'name': 'Salad', 'isActive': true, 'price': 5});
      await repo.addProduct(
          {'vendorId': 'v1', 'name': 'Draft', 'isActive': false, 'price': 4});

      expect(await repo.watchVendorProducts('v1').first, hasLength(2));
      final active = await repo.watchVendorProducts('v1', activeOnly: true).first;
      expect(active.map((p) => p.name), ['Salad']);
      expect(await repo.watchActiveProductCount('v1').first, 1);

      await repo.updateProduct(id, {'isActive': false});
      expect(await repo.watchActiveProductCount('v1').first, 0);
    });

    test('orders: disputed list and bulk status change', () async {
      final orders = db.collection('mealOrders');
      await orders.doc('o1').set({
        'vendorId': 'v1',
        'uid': 'p1',
        'status': 'placed',
        'receipt': 'disputed',
      });
      await orders.doc('o2').set({
        'vendorId': 'v1',
        'uid': 'p1',
        'status': 'placed',
      });

      final disputed = await repo.watchDisputedOrders().first;
      expect(disputed.map((o) => o.id), ['o1']);

      await repo.setOrdersStatus(['o1', 'o2'], 'accepted');
      for (final id in ['o1', 'o2']) {
        expect((await orders.doc(id).get()).data()!['status'], 'accepted');
      }
    });

    test('updateOrder writes the given fields as they are', () async {
      await db.collection('mealOrders').doc('o1').set({'status': 'placed'});
      await repo.updateOrder('o1', {'receipt': 'confirmed'});
      final d = (await db.collection('mealOrders').doc('o1').get()).data()!;
      expect(d['receipt'], 'confirmed');
      expect(d['status'], 'placed');
    });

    test('addSettlement stamps createdAt', () async {
      await repo.addSettlement({'vendorId': 'v1', 'amount': 120});
      final list = await repo.watchSettlements('v1').first;
      expect(list.single.data['amount'], 120);
      expect(list.single.data['createdAt'], isNotNull);
    });

    test('favourites: add and remove', () async {
      await db.collection('users').doc('p1').set({'role': 'player'});
      await repo.setMealFavorite('p1', 'prod1', true);
      expect(await repo.watchFavoriteMeals('p1').first, {'prod1'});
      await repo.setMealFavorite('p1', 'prod1', false);
      expect(await repo.watchFavoriteMeals('p1').first, isEmpty);
    });

    test('a MealOrder round-trips through placeOrder', () async {
      const order = MealOrder(
        id: '',
        vendorId: 'v1',
        uid: 'p1',
        playerName: 'Ali',
        phone: '0790000000',
        address: 'Amman',
        lines: [],
        totalAmount: 12,
        status: MealOrderStatus.placed,
      );
      await repo.placeOrder(order);
      final mine = await repo.watchPlayerOrders('p1').first;
      expect(mine.single.totalAmount, 12);
      expect(mine.single.playerName, 'Ali');
    });
  });

  // ── SuperAdminRepository ──────────────────────────────────────────────────

  group('SuperAdminRepository', () {
    late SuperAdminRepository repo;
    late MockFirebaseAuth auth;

    setUp(() async {
      auth = MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: 'sa1', displayName: 'Boss'),
      );
      repo = SuperAdminRepository(db, auth: auth);
      final users = db.collection('users');
      await users.doc('p1').set({'gymId': 'g1', 'role': 'player'});
      await users.doc('p2').set({'gymId': 'g1', 'role': 'player', 'deleted': true});
      await users.doc('c1').set({'gymId': 'g1', 'role': 'coach'});
      await users.doc('x1').set({'gymId': 'g2', 'role': 'player'});
      await db.collection('gyms').doc('g1').set({'gymCode': 'AAA'});
      await db.collection('gyms').doc('g2').set({'gymCode': 'BBB'});
    });

    test('watchAllUsers skips deleted accounts and adds uid', () async {
      final list = await repo.watchAllUsers().first;
      expect(list.map((u) => u['uid']).toSet(), {'p1', 'c1', 'x1'});
    });

    test('watchGymPeople filters by gym and role', () async {
      final all = await repo.watchGymPeople('g1').first;
      expect(all.map((u) => u['uid']).toSet(), {'p1', 'c1'});
      final coaches = await repo.watchGymPeople('g1', role: 'coach').first;
      expect(coaches.map((u) => u['uid']), ['c1']);
    });

    test('watchUser and getUser, null when missing', () async {
      expect((await repo.watchUser('p1').first)!['uid'], 'p1');
      expect(await repo.watchUser('nope').first, isNull);
      expect((await repo.getUser('c1'))!['role'], 'coach');
      expect(await repo.getUser('nope'), isNull);
    });

    test('gymCodeTaken ignores the gym itself', () async {
      expect(await repo.gymCodeTaken('AAA', gymId: 'g1'), isFalse);
      expect(await repo.gymCodeTaken('BBB', gymId: 'g1'), isTrue);
      // A gym whose document id is the code counts as taken too.
      expect(await repo.gymCodeTaken('g2', gymId: 'g1'), isTrue);
      expect(await repo.gymCodeTaken('ZZZ', gymId: 'g1'), isFalse);
    });

    test('setMembersGymCode copies the code onto every member', () async {
      await repo.setMembersGymCode('g1', 'NEW');
      for (final uid in ['p1', 'p2', 'c1']) {
        final d = (await db.collection('users').doc(uid).get()).data()!;
        expect(d['gymCode'], 'NEW');
      }
      final other = (await db.collection('users').doc('x1').get()).data()!;
      expect(other['gymCode'], isNull);
    });

    test('setInviteRole changes only an invite that exists', () async {
      final invites = db.collection('gyms').doc('g1').collection('memberEmails');
      await invites.doc('a@x.com').set({'role': 'coach'});
      await repo.setInviteRole('g1', 'a@x.com', 'owner');
      await repo.setInviteRole('g1', 'b@x.com', 'owner');
      expect((await invites.doc('a@x.com').get()).data()!['role'], 'owner');
      expect((await invites.doc('b@x.com').get()).exists, isFalse);
    });

    test('device lock switch round-trips', () async {
      expect(await repo.watchDeviceLock().first, isFalse);
      await repo.setDeviceLock(true);
      expect(await repo.watchDeviceLock().first, isTrue);
    });

    test('updateAppConfig merges and stamps updatedAt', () async {
      await repo.updateAppConfig({'a': 1});
      await repo.updateAppConfig({'b': 2});
      final cfg = await repo.watchAppConfig().first;
      expect(cfg['a'], 1);
      expect(cfg['b'], 2);
      expect(cfg['updatedAt'], isNotNull);
    });

    test('watchAttentionCount counts open items, skipping cancelled disputes',
        () async {
      await db.collection('feedback').add({'status': 'new'});
      await db.collection('feedback').add({'status': 'done'});
      await db.collection('mealOrders').add({'receipt': 'disputed'});
      await db
          .collection('mealOrders')
          .add({'receipt': 'disputed', 'status': 'cancelled'});
      expect(await repo.watchAttentionCount('feedback').first, 1);
      expect(await repo.watchAttentionCount('disputes').first, 1);
      expect(await repo.watchAttentionCount('unknown').first, 0);
    });

    test('pro requests: pending list and reject', () async {
      final reqs = db.collection('proRequests');
      await reqs.doc('r1').set({'status': 'pending'});
      await reqs.doc('r2').set({'status': 'approved'});
      expect((await repo.watchPendingProRequests().first).map((r) => r['id']),
          ['r1']);
      await repo.rejectProRequest('r1');
      expect((await reqs.doc('r1').get()).data()!['status'], 'rejected');
    });

    test('browse filters, and userRecords points under the user', () async {
      final q = repo.browse('users', field: 'role', isEqualTo: 'coach');
      expect((await q.get()).docs.map((d) => d.id), ['c1']);
      await repo.userRecords('p1', 'notes').add({'t': 1});
      final notes =
          await db.collection('users').doc('p1').collection('notes').get();
      expect(notes.docs, hasLength(1));
    });

    test('logAudit records who did it', () async {
      await repo.logAudit(
          action: 'config.update', targetType: 'config', targetId: 'app');
      final log = await db.collection('adminAuditLog').get();
      final d = log.docs.single.data();
      expect(d['action'], 'config.update');
      expect(d['actorUid'], 'sa1');
      expect(d['actorName'], 'Boss');
      expect(d['actorRole'], 'super_admin');
    });

    test('logAudit does nothing when nobody is signed in', () async {
      final signedOut = SuperAdminRepository(db, auth: MockFirebaseAuth());
      await signedOut.logAudit(action: 'x', targetType: 'y');
      expect((await db.collection('adminAuditLog').get()).docs, isEmpty);
    });
  });
}
