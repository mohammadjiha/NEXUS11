import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/subscription_freeze_service.dart';
import '../../../core/utils/actor_stamp.dart';
import '../../../core/utils/gym_limits.dart';
import '../../../core/utils/payment_ledger.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/utils/subscription_dates.dart';
import '../../profile/data/body_data.dart';
import '../../user/models/user_model.dart';

// ─── Payment Record ───────────────────────────────────────────────────────────

class PaymentRecord {
  final String id;
  final String type;
  final String planName;
  final double amount;
  final String paymentMethod;
  final DateTime date;
  final String playerName;
  final String playerId;

  PaymentRecord({
    required this.id,
    required this.type,
    required this.planName,
    required this.amount,
    required this.paymentMethod,
    required this.date,
    required this.playerName,
    required this.playerId,
  });

  /// Used when fetching per-user subcollection (legacy path).
  factory PaymentRecord.fromFirestore(
    DocumentSnapshot doc,
    String playerName,
    String playerId,
  ) {
    final data = doc.data() as Map<String, dynamic>;
    final ts = (data['paymentDate'] ?? data['createdAt']) as Timestamp?;
    return PaymentRecord(
      id: doc.id,
      type: data['type'] as String? ?? 'subscription',
      planName: data['planName'] as String? ?? 'Custom',
      amount: (data['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: data['paymentMethod'] as String? ?? 'cash',
      date: ts?.toDate() ?? DateTime.now(),
      playerName: playerName,
      playerId: playerId,
    );
  }

  /// Used when fetching via collectionGroup — playerUid and playerName
  /// are embedded directly in the payment document.
  factory PaymentRecord.fromFirestoreGroup(QueryDocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final ts = (data['paymentDate'] ?? data['createdAt']) as Timestamp?;
    // Derive playerUid from the document path: users/{uid}/payments/{paymentId}
    final playerUid = doc.reference.parent.parent?.id ?? '';
    return PaymentRecord(
      id: doc.id,
      type: data['type'] as String? ?? 'subscription',
      planName: data['planName'] as String? ?? 'Custom',
      amount: (data['amount'] as num?)?.toDouble() ?? 0.0,
      paymentMethod: data['paymentMethod'] as String? ?? 'cash',
      date: ts?.toDate() ?? DateTime.now(),
      playerName: data['playerName'] as String? ?? '',
      playerId: data['playerUid'] as String? ?? playerUid,
    );
  }
}

// ─── Admin Repository ─────────────────────────────────────────────────────────

class AdminRepository {
  final FirebaseFirestore _firestore;

  AdminRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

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
            } catch (_) {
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

  /// Admin broadcasts a notification — written to gyms/{gymId}/admin_notifications.
  /// A Cloud Function should fan-out to FCM / users/{uid}/notifications.
  Future<void> sendNotification({
    required String gymId,
    required String title,
    required String body,
    required String type,
    required List<String> targetGroups,
    required String adminUid,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('admin_notifications')
        .add({
          'title': title,
          'body': body,
          'type': type,
          'targetGroups': targetGroups,
          'sentBy': adminUid,
          'sentAt': FieldValue.serverTimestamp(),
        });
  }

  /// Broadcasts a gym notification via the server (Cloud Function) so the
  /// history write AND the per-recipient fan-out happen atomically server-side
  /// (L1). Previously the client wrote the history doc then looped over
  /// recipients one-by-one — closing the app mid-loop delivered to only some
  /// members. The recipient set (all_players / active / expiring / all_coaches
  /// / specific) is now resolved on the server. Returns the number messaged.
  Future<int> broadcastGymNotification({
    required String gymId,
    required String title,
    required String body,
    required String type,
    required List<String> targetGroups,
    List<String> specificUids = const [],
  }) async {
    final callable = FirebaseFunctions.instanceFor(
      region: 'us-central1',
    ).httpsCallable('broadcastGymNotification');
    final res = await callable.call(<String, dynamic>{
      'gymId': gymId,
      'title': title,
      'body': body,
      'type': type,
      'targetGroups': targetGroups,
      'specificUids': specificUids,
    });
    final d = res.data;
    return (d is Map && d['sent'] is num) ? (d['sent'] as num).toInt() : 0;
  }

  /// Also writes a notification directly to users/{uid}/notifications
  /// so the player sees it in-app without needing a Cloud Function.
  Future<void> sendDirectNotificationToUser({
    required String targetUid,
    required String title,
    required String body,
    required String type,
    required String senderUid,
  }) async {
    final batch = _firestore.batch();

    // Write the notification document
    final notifRef = _firestore
        .collection('users')
        .doc(targetUid)
        .collection('notifications')
        .doc();
    batch.set(notifRef, {
      'title': title,
      'body': body,
      'type': type,
      'read': false,
      'senderId': senderUid,
      'sentBy': senderUid,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Update lastNotifAt on the user doc so notifCooldownPassed() in
    // Firestore rules actually enforces the rate limit.
    final userRef = _firestore.collection('users').doc(targetUid);
    batch.update(userRef, {'lastNotifAt': FieldValue.serverTimestamp()});

    await batch.commit();
  }

  /// Notification history for the gym (doc id included so entries can be
  /// deleted from the UI).
  Stream<List<Map<String, dynamic>>> getNotificationHistory(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('admin_notifications')
        .orderBy('sentAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  /// Deletes ONE sent-notification history entry (the admin's log only —
  /// notifications already delivered to players are not affected).
  Future<void> deleteNotificationHistoryItem(String gymId, String docId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('admin_notifications')
        .doc(docId)
        .delete();
  }

  /// Auto-cleanup: removes history entries older than [maxAge] (default 30
  /// days) so the sent list never grows unbounded. Called opportunistically
  /// when the notifications screen opens; failures are silently ignored.
  Future<void> pruneOldNotificationHistory(
    String gymId, {
    Duration maxAge = const Duration(days: 30),
  }) async {
    try {
      final cutoff = Timestamp.fromDate(DateTime.now().subtract(maxAge));
      final old = await _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('admin_notifications')
          .where('sentAt', isLessThan: cutoff)
          .limit(400)
          .get();
      if (old.docs.isEmpty) return;
      final batch = _firestore.batch();
      for (final d in old.docs) {
        batch.delete(d.reference);
      }
      await batch.commit();
    } catch (_) {
      // Best-effort cleanup — never block the screen on it.
    }
  }

  // ── Super Admin Messages ───────────────────────────────────────────────────

  /// Messages sent from Super Admin to this gym owner.
  Stream<List<Map<String, dynamic>>> getSuperAdminMessagesStream(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('super_admin_messages')
        .orderBy('sentAt', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  Future<void> markSuperAdminMessageRead(String gymId, String msgId) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('super_admin_messages')
        .doc(msgId)
        .update({'read': true});
  }

  // ── Expenses ───────────────────────────────────────────────────────────────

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
    await callable.call(<String, dynamic>{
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
      );

  /// Lift a freeze now. Days of it not used come back off the end date.
  Future<void> unfreezePlayerSubscription({
    required String gymId,
    required String playerUid,
  }) =>
      SubscriptionFreezeService.unfreeze(uid: playerUid, gymId: gymId);

  // ── Add Coach (full — creates Firebase Auth account immediately) ──────────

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

  // ── Import Player ─────────────────────────────────────────────────────────
  /// Creates a Firebase Auth account + all Firestore docs for one imported player.
  /// Returns a map with {uid, email, password}.
  Future<Map<String, String>> importPlayer({
    required String gymId,
    required String addedByUid,
    required String firstName,
    required String lastName,
    String? email,
    String? phone,
    String? subscriptionPlan,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? discount,
    String? paymentMethod,
    double? weight,
    double? height,
    double? muscleMass,
    double? fatPercentage,
  }) async {
    final first = firstName.trim();
    final last = lastName.trim();
    final now = DateTime.now();
    final normalizedPhone = (phone == null || phone.trim().isEmpty)
        ? ''
        : normalizePhone(phone.trim());

    // Generate email if missing OR if the provided one is bad (Arabic, @gym-…).
    // Format: firstname.lastname.XXXXXX@gmail.com (all ASCII, readable)
    final providedEmail = (email ?? '').trim().toLowerCase();
    final normalizedEmail =
        (providedEmail.isNotEmpty && !_looksBadEmail(providedEmail))
        ? providedEmail
        : _generatePlayerEmail(first, last);

    // Random 10-char password via a CSPRNG (Random.secure()) — the previous
    // generator here derived every character from
    // DateTime.now().microsecondsSinceEpoch, which is both low-entropy and
    // predictable (an attacker who knows roughly when a bulk import ran
    // could brute-force the timestamp space), unlike the Random.secure()
    // generator already used for single-add in admin_players_view.dart.
    const chars = 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789';
    final secureRng = Random.secure();
    final password = List.generate(
      10,
      (_) => chars[secureRng.nextInt(chars.length)],
    ).join();

    // Create Auth account via secondary app (admin stays signed in)
    final secondaryApp = await Firebase.initializeApp(
      name: 'ImportPlayer_${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    late String uid;
    try {
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      final cred = await secondaryAuth.createUserWithEmailAndPassword(
        email: normalizedEmail,
        password: password,
      );
      uid = cred.user!.uid;
    } finally {
      await secondaryApp.delete();
    }

    final remaining = amountDue(
      total: totalAmount ?? 0,
      discount: discount ?? 0,
      paid: amountPaid ?? 0,
    );
    // An imported payment was made when that subscription began, not on the
    // day of the import — dating it today piled every imported player's money
    // onto one day of revenue.
    final paidOn = subscriptionStart ?? now;

    // ── 1. Critical: write the user document (must succeed) ───────────────
    await _firestore.collection('users').doc(uid).set({
      'uid': uid,
      'email': normalizedEmail,
      'firstName': first,
      'lastName': last,
      'phone': normalizedPhone,
      'role': 'player',
      'gymId': gymId,
      'gymCode': gymId,
      'isActive': true,
      'emailVerified': true,
      // Plaintext password itself goes to users/{uid}/credentials/current
      // (below) — never on the main doc, so it's never included in bulk
      // player-list reads. Only the boolean flag lives here.
      'temporaryPasswordSet': true,
      'authProvider': 'password',
      'subscriptionPlan': subscriptionPlan?.trim() ?? 'standard',
      'subscriptionStart': subscriptionStart != null
          ? Timestamp.fromDate(subscriptionStart)
          : null,
      'subscriptionEnd': subscriptionEnd != null
          ? subscriptionEndTimestamp(subscriptionEnd)
          : null,
      'totalAmount': totalAmount ?? 0.0,
      'amountPaid': amountPaid ?? 0.0,
      'amountRemaining': remaining,
      'discountAmount': ?discount,
      if (paymentMethod != null && paymentMethod.trim().isNotEmpty)
        'paymentMethod': paymentMethod.trim(),
      'weight': ?weight,
      'height': ?height,
      'muscleMass': ?muscleMass,
      'fatPercentage': ?fatPercentage,
      'createdAt': Timestamp.fromDate(now),
      'updatedAt': Timestamp.fromDate(now),
    });

    // ── 1a. Plaintext temp password, isolated in a locked subcollection ──
    // (see firestore.rules: users/{uid}/credentials/{doc} is readable only
    // by staff who manage this gym, never by the player themselves and
    // never via the bulk player-list query).
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('credentials')
          .doc('current')
          .set({
            'password': password,
            'setAt': FieldValue.serverTimestamp(),
            'setBy': addedByUid,
          });
    } catch (_) {
      // Best-effort: the account and main profile already exist even if
      // this write fails; the admin can still reset the password later.
    }

    // ── 1b. Payment record (best-effort) — shows up in finance stream ────
    if ((amountPaid ?? 0) > 0) {
      try {
        await _firestore
            .collection('users')
            .doc(uid)
            .collection('payments')
            .doc()
            .set({
              'type': 'subscription',
              'planName': subscriptionPlan?.trim().isNotEmpty ?? false
                  ? subscriptionPlan!.trim()
                  : 'standard',
              'amount': amountPaid,
              'paymentMethod': paymentMethod?.trim().isNotEmpty ?? false
                  ? paymentMethod!.trim()
                  : 'cash',
              'paymentDate': Timestamp.fromDate(paidOn),
              'createdAt': Timestamp.fromDate(now),
              if (subscriptionStart != null)
                'startDate': Timestamp.fromDate(subscriptionStart),
              'gymId': gymId,
              'playerUid': uid,
              'playerName': '$first $last'.trim(),
              'registeredBy': addedByUid,
              'isImport': true,
            });
      } catch (_) {
        /* non-critical */
      }
    }

    // ── 2. Secondary: gym member record (best-effort) ─────────────────────
    try {
      await _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(uid)
          .set({
            'uid': uid,
            'email': normalizedEmail,
            'role': 'player',
            'gymId': gymId,
            'firstName': first,
            'lastName': last,
            'phone': normalizedPhone,
            'status': 'active',
            'joinedAt': Timestamp.fromDate(now),
          });
    } catch (_) {
      /* non-critical — user doc already saved */
    }

    // ── 3. Secondary: invite allowlist entry (best-effort) ────────────────
    try {
      await _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('memberEmails')
          .doc(normalizedEmail)
          .set({
            'role': 'player',
            'status': 'active',
            'firstName': first,
            'lastName': last,
            'phone': normalizedPhone,
            'addedBy': addedByUid,
            'addedAt': Timestamp.fromDate(now),
          }, SetOptions(merge: true));
    } catch (_) {
      /* non-critical */
    }

    // ── 4. accountRecovery/{phoneKey} — enables phone-based password
    // recovery. Previously missing entirely for CSV-imported players, so
    // forgot-password-via-phone silently never worked for anyone imported
    // this way, from day one of their account (best-effort: doesn't block
    // player creation if it fails).
    if (normalizedPhone.isNotEmpty) {
      try {
        final recoveryRef = _firestore
            .collection('accountRecovery')
            .doc(phoneKey(normalizedPhone));
        final existing = await recoveryRef.get();
        // Skip silently rather than stealing another account's mapping —
        // consistent with updatePlayerFields()'s conflict handling.
        if (!existing.exists || existing.data()?['uid'] == uid) {
          await recoveryRef.set({
            'uid': uid,
            'email': normalizedEmail,
            'phone': normalizedPhone,
            'gymId': gymId,
            'role': 'player',
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        }
      } catch (_) {
        /* non-critical */
      }
    }

    return {'uid': uid, 'email': normalizedEmail, 'password': password};
  }

  /// Smart upsert from a CSV row:
  /// – If a player with this email/phone exists in the gym → update only the
  ///   non-null fields (never clears existing data).
  /// – If no match is found → create a brand-new player account.
  /// Returns a record: (name, wasCreated).
  Future<({String name, bool wasCreated, bool wasUpdated, String uid})>
  upsertPlayerFromCsv({
    required String gymId,
    required String addedByUid,
    // Identifiers
    String? email,
    String? phone,
    // New-player fields (needed only when creating)
    String? firstName,
    String? lastName,
    // Subscription / payment
    String? subscriptionPlan,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? discount,
    String? paymentMethod,
    // Physical / extra
    double? weight,
    double? height,
    double? muscleMass,
    double? fatPercentage,
  }) async {
    // ── 1. Try to find existing player ──────────────────────────────────────
    QuerySnapshot? snap;

    if (email != null && email.trim().isNotEmpty) {
      snap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('email', isEqualTo: email.trim().toLowerCase())
          .limit(1)
          .get();
    }

    if ((snap == null || snap.docs.isEmpty) &&
        phone != null &&
        phone.trim().isNotEmpty) {
      // Normalize: digits only, and try with/without leading zero
      final rawPhone = phone.trim();
      final digitsOnly = rawPhone.replaceAll(RegExp(r'\D'), '');
      final withZero = digitsOnly.startsWith('0') ? digitsOnly : '0$digitsOnly';
      final withoutZero = digitsOnly.startsWith('0')
          ? digitsOnly.substring(1)
          : digitsOnly;

      for (final candidate in {rawPhone, digitsOnly, withZero, withoutZero}) {
        snap = await _firestore
            .collection('users')
            .where('gymId', isEqualTo: gymId)
            .where('phone', isEqualTo: candidate)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) break;
      }
    }

    // ── Fallback: lookup by full name (covers players with no phone/email) ──
    // Two equality filters (gymId + firstName) — no composite index required.
    // lastName is filtered client-side to avoid a third equality field.
    if ((snap == null || snap.docs.isEmpty) &&
        firstName != null &&
        firstName.trim().isNotEmpty) {
      final first = firstName.trim();
      final last = (lastName ?? '').trim().toLowerCase();
      final nameSnap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('firstName', isEqualTo: first)
          .get();
      final match = nameSnap.docs.where((doc) {
        final d = doc.data();
        final lg = (d['lastName'] as String? ?? '').trim().toLowerCase();
        return lg == last;
      }).toList();
      if (match.isNotEmpty) {
        snap = nameSnap; // reuse the QuerySnapshot type
        // Replace docs with single match by re-querying by uid
        final uid = match.first.id;
        final docSnap = await _firestore.collection('users').doc(uid).get();
        if (docSnap.exists) {
          // Wrap in a minimal-work approach: just use match.first directly
          final doc = match.first;
          final data = doc.data();
          final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
              .trim();
          final updates = <String, dynamic>{
            'updatedAt': FieldValue.serverTimestamp(),
          };
          void maybeSet(String key, dynamic value) {
            if (value != null) updates[key] = value;
          }

          maybeSet(
            'subscriptionPlan',
            subscriptionPlan?.trim().isNotEmpty ?? false
                ? subscriptionPlan!.trim()
                : null,
          );
          if (subscriptionStart != null) {
            updates['subscriptionStart'] = Timestamp.fromDate(
              subscriptionStart,
            );
          }
          if (subscriptionEnd != null) {
            updates['subscriptionEnd'] = subscriptionEndTimestamp(subscriptionEnd);
          }
          maybeSet('totalAmount', totalAmount);
          maybeSet('discountAmount', discount);
          maybeSet(
            'paymentMethod',
            paymentMethod?.trim().isNotEmpty ?? false
                ? paymentMethod!.trim()
                : null,
          );
          maybeSet('weight', weight);
          maybeSet('height', height);
          maybeSet('muscleMass', muscleMass);
          maybeSet('fatPercentage', fatPercentage);
          if (amountPaid != null) {
            updates['amountPaid'] = amountPaid;
            final total =
                totalAmount ?? (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
            final disc =
                discount ?? (data['discountAmount'] as num?)?.toDouble() ?? 0.0;
            final remaining = total - disc - amountPaid;
            updates['amountRemaining'] = remaining < 0 ? 0.0 : remaining;
          }
          final wasUpdated =
              _fieldChanged(
                subscriptionPlan?.trim().isNotEmpty ?? false
                    ? subscriptionPlan!.trim()
                    : null,
                data['subscriptionPlan'],
              ) ||
              _fieldChanged(subscriptionStart, data['subscriptionStart']) ||
              _fieldChanged(subscriptionEnd, data['subscriptionEnd']) ||
              _fieldChanged(totalAmount, data['totalAmount']) ||
              _fieldChanged(amountPaid, data['amountPaid']) ||
              _fieldChanged(discount, data['discountAmount']) ||
              _fieldChanged(
                paymentMethod?.trim().isNotEmpty ?? false
                    ? paymentMethod!.trim()
                    : null,
                data['paymentMethod'],
              ) ||
              _fieldChanged(weight, data['weight']) ||
              _fieldChanged(height, data['height']) ||
              _fieldChanged(muscleMass, data['muscleMass']) ||
              _fieldChanged(fatPercentage, data['fatPercentage']);
          if (wasUpdated && updates.length > 1) {
            await _applyImportUpdate(
                doc.id, data, updates, gymId, addedByUid);
          }
          return (
            name: name.isEmpty ? first : name,
            wasCreated: false,
            wasUpdated: wasUpdated,
            uid: doc.id,
          );
        }
      }
    }

    // ── 2. Player exists → merge non-null fields ──────────────────────────
    if (snap != null && snap.docs.isNotEmpty) {
      final doc = snap.docs.first;
      final uid = doc.id;
      final data = doc.data() as Map<String, dynamic>;
      final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
          .trim();

      final updates = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };

      void maybeSet(String key, dynamic value) {
        if (value != null) updates[key] = value;
      }

      maybeSet(
        'subscriptionPlan',
        subscriptionPlan?.trim().isNotEmpty ?? false
            ? subscriptionPlan!.trim()
            : null,
      );
      if (subscriptionStart != null) {
        updates['subscriptionStart'] = Timestamp.fromDate(subscriptionStart);
      }
      if (subscriptionEnd != null) {
        updates['subscriptionEnd'] = subscriptionEndTimestamp(subscriptionEnd);
      }
      maybeSet('totalAmount', totalAmount);
      maybeSet('discountAmount', discount);
      maybeSet(
        'paymentMethod',
        paymentMethod?.trim().isNotEmpty ?? false
            ? paymentMethod!.trim()
            : null,
      );
      maybeSet('weight', weight);
      maybeSet('height', height);
      maybeSet('muscleMass', muscleMass);
      maybeSet('fatPercentage', fatPercentage);

      if (amountPaid != null) {
        updates['amountPaid'] = amountPaid;
        final total =
            totalAmount ?? (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final disc =
            discount ?? (data['discountAmount'] as num?)?.toDouble() ?? 0.0;
        final remaining = total - disc - amountPaid;
        updates['amountRemaining'] = remaining < 0 ? 0.0 : remaining;
      }

      final wasUpdated =
          _fieldChanged(
            subscriptionPlan?.trim().isNotEmpty ?? false
                ? subscriptionPlan!.trim()
                : null,
            data['subscriptionPlan'],
          ) ||
          _fieldChanged(subscriptionStart, data['subscriptionStart']) ||
          _fieldChanged(subscriptionEnd, data['subscriptionEnd']) ||
          _fieldChanged(totalAmount, data['totalAmount']) ||
          _fieldChanged(amountPaid, data['amountPaid']) ||
          _fieldChanged(discount, data['discountAmount']) ||
          _fieldChanged(
            paymentMethod?.trim().isNotEmpty ?? false
                ? paymentMethod!.trim()
                : null,
            data['paymentMethod'],
          ) ||
          _fieldChanged(weight, data['weight']) ||
          _fieldChanged(height, data['height']) ||
          _fieldChanged(muscleMass, data['muscleMass']) ||
          _fieldChanged(fatPercentage, data['fatPercentage']);
      if (wasUpdated && updates.length > 1) {
        await _applyImportUpdate(uid, data, updates, gymId, addedByUid);
      }
      return (
        name: name.isEmpty ? (email ?? phone ?? '?') : name,
        wasCreated: false,
        wasUpdated: wasUpdated,
        uid: uid,
      );
    }

    // ── 3. Player not found → create new ─────────────────────────────────
    final first = (firstName ?? '').trim();
    final last = (lastName ?? '').trim();
    if (first.isEmpty) {
      throw Exception('لاعب غير موجود ولا يوجد اسم لإضافته (email: $email)');
    }

    final res = await importPlayer(
      gymId: gymId,
      addedByUid: addedByUid,
      firstName: first,
      lastName: last,
      email: email,
      phone: phone,
      subscriptionPlan: subscriptionPlan,
      subscriptionStart: subscriptionStart,
      subscriptionEnd: subscriptionEnd,
      totalAmount: totalAmount ?? 0,
      amountPaid: amountPaid ?? 0,
      discount: discount,
      paymentMethod: paymentMethod,
      weight: weight,
      height: height,
      muscleMass: muscleMass,
      fatPercentage: fatPercentage,
    );
    return (
      name: '$first $last'.trim(),
      wasCreated: true,
      wasUpdated: true,
      uid: res['uid'] ?? '',
    );
  }

  /// Writes an import's changes to an existing player. When the paid figure
  /// moved, the difference goes in the ledger too (an 'adjustment' when it
  /// went down) — an import used to change amountPaid with no payment at all,
  /// so the money never reached the Finance screen.
  Future<void> _applyImportUpdate(
    String uid,
    Map<String, dynamic> before,
    Map<String, dynamic> updates,
    String gymId,
    String addedByUid,
  ) async {
    final userRef = _firestore.collection('users').doc(uid);
    final batch = _firestore.batch();
    final newPaid = (updates['amountPaid'] as num?)?.toDouble();
    final delta = newPaid == null
        ? 0.0
        : newPaid - ((before['amountPaid'] as num?)?.toDouble() ?? 0.0);
    if (delta != 0) {
      final paymentRef = userRef.collection('payments').doc();
      final start = updates['subscriptionStart'] ?? before['subscriptionStart'];
      final name =
          '${before['firstName'] ?? ''} ${before['lastName'] ?? ''}'.trim();
      batch.set(paymentRef, {
        'type': delta > 0 ? 'subscription' : 'adjustment',
        'planName':
            updates['subscriptionPlan'] ?? before['subscriptionPlan'] ?? 'standard',
        'amount': delta,
        'amountRemaining': updates['amountRemaining'],
        'paymentMethod':
            updates['paymentMethod'] ?? before['paymentMethod'] ?? 'cash',
        // Dated when the subscription began, like a new import.
        'paymentDate': start is Timestamp ? start : FieldValue.serverTimestamp(),
        if (start is Timestamp) 'startDate': start,
        'createdAt': FieldValue.serverTimestamp(),
        'gymId': gymId,
        'playerUid': uid,
        'playerName': name,
        'registeredBy': addedByUid,
        'isImport': true,
      });
      updates['lastPaymentId'] = paymentRef.id;
    }
    batch.update(userRef, {...updates, ...actorStamp()});
    await batch.commit();
    await mirrorFinanceToMember(_firestore, gymId: gymId, uid: uid);
  }

  /// Read-only lookup — checks if a player exists without writing anything.
  /// Returns (exists, uid, existingName).
  Future<({bool exists, String uid, String existingName})> checkPlayerExists({
    required String gymId,
    String? email,
    String? phone,
    String? firstName,
    String? lastName,
  }) async {
    QuerySnapshot? snap;

    if (email != null && email.trim().isNotEmpty) {
      snap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('email', isEqualTo: email.trim().toLowerCase())
          .limit(1)
          .get();
    }

    if ((snap == null || snap.docs.isEmpty) &&
        phone != null &&
        phone.trim().isNotEmpty) {
      final raw = phone.trim();
      final digits = raw.replaceAll(RegExp(r'\D'), '');
      final withZ = digits.startsWith('0') ? digits : '0$digits';
      final withoutZ = digits.startsWith('0') ? digits.substring(1) : digits;
      for (final c in {raw, digits, withZ, withoutZ}) {
        snap = await _firestore
            .collection('users')
            .where('gymId', isEqualTo: gymId)
            .where('phone', isEqualTo: c)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) break;
      }
    }

    // Name fallback: gymId + firstName (two equality filters, no composite index).
    // lastName is filtered client-side.
    if ((snap == null || snap.docs.isEmpty) &&
        firstName != null &&
        firstName.trim().isNotEmpty) {
      final first = firstName.trim();
      final last = (lastName ?? '').trim().toLowerCase();
      final nSnap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('firstName', isEqualTo: first)
          .get();
      final match = nSnap.docs.where((doc) {
        final d = doc.data();
        return (d['lastName'] as String? ?? '').trim().toLowerCase() == last;
      }).toList();
      if (match.isNotEmpty) {
        final doc = match.first;
        final d = doc.data();
        return (
          exists: true,
          uid: doc.id,
          existingName: '${d['firstName'] ?? ''} ${d['lastName'] ?? ''}'.trim(),
        );
      }
    }

    if (snap != null && snap.docs.isNotEmpty) {
      final doc = snap.docs.first;
      final d = doc.data() as Map<String, dynamic>;
      return (
        exists: true,
        uid: doc.id,
        existingName: '${d['firstName'] ?? ''} ${d['lastName'] ?? ''}'.trim(),
      );
    }
    return (exists: false, uid: '', existingName: '');
  }

  /// Manually update arbitrary fields on a player document.
  /// Generic field patcher used by bulk/CSV-import flows. If [fields]
  /// contains a 'phone' key, this also keeps /accountRecovery in sync
  /// (delete stale old-phone entry, write/refresh the new one) — the same
  /// sync that updateCoachInfo() and coach_repository's updatePlayer()
  /// already do for their own call sites. Without this, a phone number
  /// changed via CSV import would silently break phone-based password
  /// recovery for that player, exactly like the updateCoachInfo bug.
  Future<void> updatePlayerFields(
    String uid,
    Map<String, dynamic> fields,
  ) async {
    // The money goes through the ledger (and gets its amountRemaining
    // recomputed) — never written raw onto the account.
    const moneyKeys = ['totalAmount', 'amountPaid', 'discountAmount'];
    if (moneyKeys.any(fields.containsKey)) {
      fields = {...fields};
      final money = <String, dynamic>{
        for (final k in moneyKeys)
          if (fields.containsKey(k)) k: fields.remove(k),
      };
      final before =
          (await _firestore.collection('users').doc(uid).get()).data() ??
              const <String, dynamic>{};
      double read(String k) =>
          ((money[k] ?? before[k]) as num?)?.toDouble() ?? 0.0;
      money['amountRemaining'] = amountDue(
        total: read('totalAmount'),
        discount: read('discountAmount'),
        paid: read('amountPaid'),
      );
      money['updatedAt'] = FieldValue.serverTimestamp();
      await _applyImportUpdate(uid, before, money,
          before['gymId'] as String? ?? '',
          FirebaseAuth.instance.currentUser?.uid ?? '');
    }
    await _updatePlayerFieldsOnUser(uid, fields);
    // The body half — weight, height, goal, level… — onto the player's own
    // metrics document as well. This used to stop at users/{uid}: a
    // spreadsheet import set the height the staff saw while the player's app
    // (and the plan computed from it) kept the old one.
    final body = bodyMetricsPatch(fields);
    if (body.isNotEmpty) {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('metrics')
          .doc('body_composition')
          .set({...body, 'userId': uid}, SetOptions(merge: true));
    }
  }

  Future<void> _updatePlayerFieldsOnUser(
    String uid,
    Map<String, dynamic> fields,
  ) async {
    final userRef = _firestore.collection('users').doc(uid);

    // Does this edit touch any field the members mirror renders (name/phone)?
    // If so we must (a) read the current doc for gymId + to merge the OTHER
    // half of the name, and (b) write the members mirror too — otherwise the
    // gym_members_sheet panel / member-count / userBelongsToGym() see a stale
    // name or phone. This matches the coach path (coach_repository.updatePlayer
    // + updateCoachInfo), which already keeps the mirror in sync (M1).
    final touchesPhone = fields.containsKey('phone');
    final touchesMirror =
        touchesPhone ||
        fields.containsKey('firstName') ||
        fields.containsKey('lastName') ||
        fields.containsKey('displayName');

    Map<String, dynamic>? currentData;
    if (touchesMirror) {
      currentData = (await userRef.get()).data();
    }
    final gymId = currentData?['gymId'] as String? ?? '';
    final email =
        (currentData?['email'] as String?)?.trim().toLowerCase() ?? '';
    final role = currentData?['role'] as String? ?? 'player';

    // Normalize the phone once (store the normalized form, not the raw CSV/UI
    // shape) and build the user-doc payload.
    String? normalizedNewPhone;
    if (touchesPhone) {
      final newPhone = (fields['phone'] as String?)?.trim() ?? '';
      normalizedNewPhone = newPhone.isEmpty ? '' : normalizePhone(newPhone);
    }
    final userPayload = <String, dynamic>{
      ...fields,
      'phone': ?normalizedNewPhone,
      'updatedAt': FieldValue.serverTimestamp(),
    };

    // Members mirror patch — only the fields GymMember actually shows.
    // set(merge:true) so a missing/legacy mirror self-heals and the edit is
    // never failed because of it.
    DocumentReference<Map<String, dynamic>>? memberRef;
    Map<String, dynamic>? memberPatch;
    if (touchesMirror && gymId.isNotEmpty) {
      final newFirst =
          (fields['firstName'] as String?)?.trim() ??
          (currentData?['firstName'] as String?)?.trim() ??
          '';
      final newLast =
          (fields['lastName'] as String?)?.trim() ??
          (currentData?['lastName'] as String?)?.trim() ??
          '';
      final displayName = [
        newFirst,
        newLast,
      ].where((p) => p.isNotEmpty).join(' ');
      memberPatch = {
        if (fields.containsKey('firstName')) 'firstName': newFirst,
        if (fields.containsKey('lastName')) 'lastName': newLast,
        if (displayName.isNotEmpty) 'displayName': displayName,
        'phone': ?normalizedNewPhone,
        'updatedAt': FieldValue.serverTimestamp(),
      };
      memberRef = _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(uid);
    }

    // ── Phone re-keying for accountRecovery (only when the phone changed) ──
    if (touchesPhone) {
      final oldPhone = (currentData?['phone'] as String?)?.trim();
      final newRecoveryKey =
          (normalizedNewPhone == null || normalizedNewPhone.isEmpty)
          ? null
          : phoneKey(normalizedNewPhone);
      final oldRecoveryKey = (oldPhone == null || oldPhone.isEmpty)
          ? null
          : phoneKey(normalizePhone(oldPhone));

      if (newRecoveryKey != oldRecoveryKey) {
        // Check for a conflicting mapping BEFORE writing anything, so the whole
        // update fails atomically instead of silently changing the phone while
        // /accountRecovery/{newPhoneKey} keeps pointing at a DIFFERENT account
        // (which would make forgot-password-via-phone reset the wrong account).
        if (newRecoveryKey != null) {
          final existing = await _firestore
              .collection('accountRecovery')
              .doc(newRecoveryKey)
              .get();
          if (existing.exists && existing.data()?['uid'] != uid) {
            throw Exception(
              'This phone number is already registered to another account.',
            );
          }
        }

        final batch = _firestore.batch();
        batch.update(userRef, userPayload);
        if (memberRef != null) {
          batch.set(memberRef, memberPatch!, SetOptions(merge: true));
        }
        if (oldRecoveryKey != null) {
          batch.delete(
            _firestore.collection('accountRecovery').doc(oldRecoveryKey),
          );
        }
        if (newRecoveryKey != null) {
          batch.set(
            _firestore.collection('accountRecovery').doc(newRecoveryKey),
            {
              'uid': uid,
              'email': email,
              'phone': normalizedNewPhone,
              'gymId': gymId,
              'role': role,
              'updatedAt': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
        }
        await batch.commit();
        return;
      }
    }

    // No accountRecovery re-keying needed — write the user doc, plus the
    // members mirror in the same batch when a mirror field changed.
    if (memberRef != null) {
      final batch = _firestore.batch();
      batch.update(userRef, userPayload);
      batch.set(memberRef, memberPatch!, SetOptions(merge: true));
      await batch.commit();
    } else {
      await userRef.update(userPayload);
    }
  }

  /// Returns duplicate groups (same full name, ≥2 records) without deleting.
  /// Each entry: { 'name': String, 'docs': List<Map> } where each doc map has
  /// id, firstName, lastName, phone, email, subscriptionPlan, updatedAt.
  Future<List<Map<String, dynamic>>> getDuplicateGroups(String gymId) async {
    final snap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .get();

    final byName = <String, List<QueryDocumentSnapshot>>{};
    for (final doc in snap.docs) {
      final d = doc.data();
      final first = (d['firstName'] ?? '').toString().trim();
      final last = (d['lastName'] ?? '').toString().trim();
      final key = '$first $last'.trim().toLowerCase();
      if (key.isEmpty) continue;
      byName.putIfAbsent(key, () => []).add(doc);
    }

    final groups = <Map<String, dynamic>>[];
    for (final entry in byName.entries) {
      if (entry.value.length < 2) continue;
      // Sort newest first
      int ts(QueryDocumentSnapshot d) {
        final m = d.data() as Map<String, dynamic>;
        return ((m['updatedAt'] ?? m['createdAt']) as Timestamp?)
                ?.millisecondsSinceEpoch ??
            0;
      }

      entry.value.sort((a, b) => ts(b).compareTo(ts(a)));

      final docs = entry.value.map((doc) {
        final d = doc.data() as Map<String, dynamic>;
        return {
          'id': doc.id,
          'firstName': d['firstName'] ?? '',
          'lastName': d['lastName'] ?? '',
          'phone': d['phone'] ?? '',
          'email': d['email'] ?? '',
          'subscriptionPlan': d['subscriptionPlan'] ?? '',
          'updatedAt': d['updatedAt'] ?? d['createdAt'],
        };
      }).toList();

      groups.add({
        'name':
            '${entry.value.first.get('firstName')} ${entry.value.first.get('lastName')}'
                .trim(),
        'count': entry.value.length,
        'docs': docs,
      });
    }
    return groups;
  }

  /// Deduplicates players by name: keeps the newest record (most recently
  /// created/updated) and merges any non-null fields from the older duplicates
  /// into it, then deletes the older duplicates.
  /// Returns the number of documents deleted.
  Future<int> deduplicatePlayers(String gymId) async {
    final snap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .get();

    // Group docs by normalised full name
    final byName = <String, List<QueryDocumentSnapshot>>{};
    for (final doc in snap.docs) {
      final d = doc.data();
      final first = (d['firstName'] ?? '').toString().trim();
      final last = (d['lastName'] ?? '').toString().trim();
      final key = '$first $last'.trim().toLowerCase();
      if (key.isEmpty) continue;
      byName.putIfAbsent(key, () => []).add(doc);
    }

    int deleted = 0;

    for (final group in byName.values) {
      if (group.length < 2) continue;

      // Sort newest first (by updatedAt, then createdAt)
      int ts(QueryDocumentSnapshot d) {
        final m = d.data() as Map<String, dynamic>;
        return ((m['updatedAt'] ?? m['createdAt']) as Timestamp?)
                ?.millisecondsSinceEpoch ??
            0;
      }

      group.sort((a, b) => ts(b).compareTo(ts(a)));

      final keeper = group.first;
      final keeperData = Map<String, dynamic>.from(
        keeper.data() as Map<String, dynamic>,
      );

      // Merge non-null fields from older records that the keeper is missing
      for (final old in group.skip(1)) {
        final oldData = old.data() as Map<String, dynamic>;
        for (final e in oldData.entries) {
          final v = e.value;
          if (v == null) continue;
          if (v is String && v.isEmpty) continue;
          // Only fill in fields the keeper doesn't have
          if (keeperData[e.key] == null ||
              (keeperData[e.key] is String &&
                  (keeperData[e.key] as String).isEmpty)) {
            keeperData[e.key] = v;
          }
        }
      }

      // Persist merged data
      keeperData['uid'] = keeper.id;
      await _firestore.collection('users').doc(keeper.id).set(keeperData);

      // Delete older duplicates
      for (final old in group.skip(1)) {
        await _firestore.collection('users').doc(old.id).delete();
        deleted++;
      }
    }

    return deleted;
  }

  /// Update an existing player's subscription/payment data from a CSV row.
  /// Looks up the player by email (falls back to phone).
  /// Returns the player's name if found, throws if not found.
  Future<String> updatePlayerFromCsv({
    required String gymId,
    required String email,
    String? phone,
    String? subscriptionPlan,
    DateTime? subscriptionStart,
    DateTime? subscriptionEnd,
    double? totalAmount,
    double? amountPaid,
    double? discount,
    String? paymentMethod,
  }) async {
    // Find player by email in this gym
    QuerySnapshot snap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('email', isEqualTo: email.trim().toLowerCase())
        .limit(1)
        .get();

    // Fallback: search by phone
    if (snap.docs.isEmpty && phone != null && phone.trim().isNotEmpty) {
      snap = await _firestore
          .collection('users')
          .where('gymId', isEqualTo: gymId)
          .where('phone', isEqualTo: phone.trim())
          .limit(1)
          .get();
    }

    if (snap.docs.isEmpty) {
      throw Exception('لم يُعثر على لاعب بهذا الإيميل أو الرقم');
    }

    final doc = snap.docs.first;
    final uid = doc.id;
    final data = doc.data() as Map<String, dynamic>;
    final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'.trim();

    final updates = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (subscriptionPlan != null && subscriptionPlan.trim().isNotEmpty) {
      updates['subscriptionPlan'] = subscriptionPlan.trim();
    }
    if (subscriptionStart != null) {
      updates['subscriptionStart'] = Timestamp.fromDate(subscriptionStart);
    }
    if (subscriptionEnd != null) {
      updates['subscriptionEnd'] = subscriptionEndTimestamp(subscriptionEnd);
    }
    if (totalAmount != null) {
      updates['totalAmount'] = totalAmount;
    }
    if (amountPaid != null) {
      updates['amountPaid'] = amountPaid;
      final total =
          totalAmount ?? (data['totalAmount'] as num?)?.toDouble() ?? 0.0;
      final disc =
          discount ?? (data['discountAmount'] as num?)?.toDouble() ?? 0.0;
      final remaining = total - disc - amountPaid;
      updates['amountRemaining'] = remaining < 0 ? 0.0 : remaining;
    }
    if (discount != null) {
      updates['discountAmount'] = discount;
    }
    if (paymentMethod != null && paymentMethod.trim().isNotEmpty) {
      updates['paymentMethod'] = paymentMethod.trim();
    }

    await _applyImportUpdate(uid, data, updates, gymId,
        FirebaseAuth.instance.currentUser?.uid ?? '');
    return name;
  }

  /// Returns true if the CSV [csv] value meaningfully differs from [stored].
  /// Returns false when [csv] is null (field not in CSV → don't touch it).
  bool _fieldChanged(dynamic csv, dynamic stored) {
    if (csv == null) return false;
    if (stored == null) return true;
    if (csv is double && stored is num) {
      return (csv - stored.toDouble()).abs() > 0.01;
    }
    if (csv is DateTime && stored is Timestamp) {
      final d = stored.toDate();
      return csv.year != d.year || csv.month != d.month || csv.day != d.day;
    }
    if (csv is String && stored is String) return csv.trim() != stored.trim();
    return csv != stored;
  }

  // ── Email generation ─────────────────────────────────────────────────────
  static const _arabicMap = {
    'ا': 'a',
    'أ': 'a',
    'إ': 'a',
    'آ': 'a',
    'ب': 'b',
    'ت': 't',
    'ث': 'th',
    'ج': 'j',
    'ح': 'h',
    'خ': 'kh',
    'د': 'd',
    'ذ': 'dh',
    'ر': 'r',
    'ز': 'z',
    'س': 's',
    'ش': 'sh',
    'ص': 's',
    'ض': 'd',
    'ط': 't',
    'ظ': 'z',
    'ع': 'a',
    'غ': 'gh',
    'ف': 'f',
    'ق': 'q',
    'ك': 'k',
    'ل': 'l',
    'م': 'm',
    'ن': 'n',
    'ه': 'h',
    'و': 'w',
    'ي': 'y',
    'ى': 'a',
    'ة': 'h',
    'ئ': 'y',
    'ء': '',
    'ؤ': 'w',
    'لا': 'la',
    'ال': 'al',
  };

  /// Converts Arabic (or mixed) name part to lowercase ASCII letters only.
  String _transliterate(String input) {
    // Strip Arabic diacritics (tashkeel) and tatweel before processing
    final stripped = input.replaceAll(RegExp(r'[ؐ-ًؚ-ٰٟـ]'), '');

    final buf = StringBuffer();
    for (var i = 0; i < stripped.length; i++) {
      final ch = stripped[i];
      // Check two-char sequence first (لا, ال)
      if (i + 1 < stripped.length) {
        final two = stripped.substring(i, i + 2);
        if (_arabicMap.containsKey(two)) {
          buf.write(_arabicMap[two]);
          i++;
          continue;
        }
      }
      if (_arabicMap.containsKey(ch)) {
        buf.write(_arabicMap[ch]);
      } else if (RegExp(r'[a-zA-Z]').hasMatch(ch)) {
        buf.write(ch.toLowerCase());
      }
      // skip spaces, digits, symbols, unknown chars
    }
    final result = buf.toString().replaceAll(RegExp(r'[^a-z]'), '');
    return result.isEmpty ? 'player' : result;
  }

  /// True if an email is the old/bad auto-generated kind (Arabic, .nexus,
  /// @gym-…, or missing '@') and should be replaced with a clean English one.
  bool _looksBadEmail(String e) {
    final v = e.trim().toLowerCase();
    if (v.isEmpty || !v.contains('@')) return true;
    if (RegExp(r'[؀-ۿ]').hasMatch(v)) return true; // Arabic characters
    if (v.contains('.nexus')) return true;
    if (RegExp(r'@gym-').hasMatch(v)) return true;
    if (RegExp(r'^u\d{10,}@').hasMatch(v)) return true;
    if (RegExp(r'^p09\d+@').hasMatch(v)) return true;
    return false;
  }

  /// Generates a unique-ish email: firstname.lastname.XXXXXX@gmail.com
  String _generatePlayerEmail(String firstName, String lastName) {
    final f = _transliterate(firstName);
    final l = _transliterate(lastName);
    const chars = 'abcdefghjkmnpqrstuvwxyz23456789';
    final seed = DateTime.now().microsecondsSinceEpoch;
    final rand = List.generate(
      6,
      (i) => chars[(seed + i * 7919) % chars.length],
    ).join();
    final local = [f, l, rand].where((s) => s.isNotEmpty).join('.');
    return '$local@gmail.com';
  }



  // ── Backfill payment records for existing players ─────────────────────────
  /// For every player who has amountPaid > 0 but no payment record yet,
  /// creates a single payment record so the finance view shows correct revenue.
  Future<Map<String, int>> backfillPaymentRecords(String gymId) async {
    // 1. Get all players
    final playersSnap = await _firestore
        .collection('users')
        .where('gymId', isEqualTo: gymId)
        .where('role', isEqualTo: 'player')
        .get();

    int created = 0, skipped = 0;

    for (final playerDoc in playersSnap.docs) {
      final data = playerDoc.data();
      final amountPaid = (data['amountPaid'] as num?)?.toDouble() ?? 0;
      if (amountPaid <= 0) {
        skipped++;
        continue;
      }

      // 2. Check if payment record already exists
      final existing = await _firestore
          .collection('users')
          .doc(playerDoc.id)
          .collection('payments')
          .limit(1)
          .get();

      if (existing.docs.isNotEmpty) {
        skipped++;
        continue;
      }

      // 3. Create backfill record
      final createdAt = (data['createdAt'] as Timestamp?) ?? Timestamp.now();
      final name = '${data['firstName'] ?? ''} ${data['lastName'] ?? ''}'
          .trim();
      try {
        await _firestore
            .collection('users')
            .doc(playerDoc.id)
            .collection('payments')
            .doc()
            .set({
              'type': 'subscription',
              'planName': data['subscriptionPlan'] ?? 'standard',
              'amount': amountPaid,
              'paymentMethod': data['paymentMethod'] ?? 'cash',
              'paymentDate': createdAt,
              'createdAt': createdAt,
              'gymId': gymId,
              'playerUid': playerDoc.id,
              'playerName': name,
              // The person running the backfill (firestore.rules checks it).
              'registeredBy': FirebaseAuth.instance.currentUser?.uid ?? '',
              'isBackfill': true,
            });
        created++;
      } catch (_) {
        skipped++;
      }
    }

    return {'created': created, 'skipped': skipped};
  }

  // ── Fix bad player emails (Arabic / @gym- / uXXXX@ …) ────────────────────────
  /// Calls the server (Admin SDK) to repair the real Firebase Auth login email
  /// AND the Firestore email for every player in the gym, so login == displayed.
  /// Returns a summary: { migrated, skipped, failed }.
  Future<Map<String, int>> migratePlayerEmails(String gymId) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'fixGymPlayerEmails',
    );
    final res = await callable.call(<String, dynamic>{'gymId': gymId});
    final data = res.data;
    int asInt(dynamic v) => v is int ? v : (v is num ? v.toInt() : 0);
    return {
      'migrated': asInt(data is Map ? data['fixed'] : 0),
      'skipped': asInt(data is Map ? data['skipped'] : 0),
      'failed': asInt(data is Map ? data['failed'] : 0),
    };
  }

  /// Audits Firebase Auth accounts. Pass deleteOrphans=false to preview, true to
  /// delete confirmed-junk orphans (no player data + junk email + no reference).
  /// Returns the server report: { linked, mislinked, orphans, deleted, … }.
  Future<Map<String, dynamic>> auditPlayerAccounts({
    required bool deleteOrphans,
  }) async {
    final callable = FirebaseFunctions.instance.httpsCallable(
      'auditPlayerAccounts',
    );
    final res = await callable.call(<String, dynamic>{
      'deleteOrphans': deleteOrphans,
    });
    final d = res.data;
    return d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};
  }

  // ── Import History ───────────────────────────────────────────────────────────

  /// Saves a summary record after each CSV/Excel import.
  Future<void> saveImportHistory({
    required String gymId,
    required String addedByUid,
    required String fileName,
    required int newCount,
    required int updatedCount,
    required int existingCount,
    required int failedCount,
  }) async {
    await _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('importHistory')
        .add({
          'gymId': gymId,
          'addedByUid': addedByUid,
          'fileName': fileName,
          'uploadedAt': FieldValue.serverTimestamp(),
          'newCount': newCount,
          'updatedCount': updatedCount,
          'existingCount': existingCount,
          'failedCount': failedCount,
          'totalCount': newCount + updatedCount + existingCount + failedCount,
        });
  }

  /// Streams the 20 most recent import history records for this gym.
  Stream<List<ImportHistoryEntry>> getImportHistoryStream(String gymId) {
    return _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('importHistory')
        .orderBy('uploadedAt', descending: true)
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => ImportHistoryEntry.fromFirestore(d))
              .toList(),
        );
  }
}

// ─── Import History Model ─────────────────────────────────────────────────────

class ImportHistoryEntry {
  final String id;
  final String fileName;
  final DateTime uploadedAt;
  final String addedByUid;
  final int newCount;
  final int updatedCount;
  final int existingCount;
  final int failedCount;
  final int totalCount;

  const ImportHistoryEntry({
    required this.id,
    required this.fileName,
    required this.uploadedAt,
    required this.addedByUid,
    required this.newCount,
    required this.updatedCount,
    required this.existingCount,
    required this.failedCount,
    required this.totalCount,
  });

  factory ImportHistoryEntry.fromFirestore(DocumentSnapshot doc) {
    final d = doc.data() as Map<String, dynamic>;
    final ts = d['uploadedAt'] as Timestamp?;
    return ImportHistoryEntry(
      id: doc.id,
      fileName: d['fileName'] as String? ?? '—',
      uploadedAt: ts?.toDate() ?? DateTime.now(),
      addedByUid: d['addedByUid'] as String? ?? '',
      newCount: (d['newCount'] as num?)?.toInt() ?? 0,
      updatedCount: (d['updatedCount'] as num?)?.toInt() ?? 0,
      existingCount: (d['existingCount'] as num?)?.toInt() ?? 0,
      failedCount: (d['failedCount'] as num?)?.toInt() ?? 0,
      totalCount: (d['totalCount'] as num?)?.toInt() ?? 0,
    );
  }
}

// ─── Providers ────────────────────────────────────────────────────────────────

final adminRepositoryProvider = Provider((ref) => AdminRepository());

final adminPlayersProvider = StreamProvider.family<List<UserModel>, String>((
  ref,
  gymId,
) {
  return ref.watch(adminRepositoryProvider).getPlayersStream(gymId);
});

final adminCoachesProvider = StreamProvider.family<List<UserModel>, String>((
  ref,
  gymId,
) {
  return ref.watch(adminRepositoryProvider).getCoachesStream(gymId);
});

final adminPaymentsProvider =
    StreamProvider.family<List<PaymentRecord>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getPaymentsStream(gymId);
    });

/// Streams the gym document — provides gymName, city, etc.
final gymInfoProvider = StreamProvider.family<Map<String, dynamic>, String>((
  ref,
  gymId,
) {
  return FirebaseFirestore.instance
      .collection('gyms')
      .doc(gymId)
      .snapshots()
      .map((doc) => doc.data() ?? {});
});

final adminExpensesProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getExpensesStream(gymId);
    });

final subscriptionPlansProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref
          .watch(adminRepositoryProvider)
          .getSubscriptionPlansStream(gymId);
    });

final importHistoryProvider =
    StreamProvider.family<List<ImportHistoryEntry>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getImportHistoryStream(gymId);
    });

final todayCheckInsProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref.watch(adminRepositoryProvider).getTodayCheckInsStream(gymId);
    });

/// Full check-in history for one player. Key = (gymId, playerUid).
/// autoDispose so re-opening the screen re-fetches fresh data after new
/// check-ins instead of showing a stale cached result.
final playerCheckInHistoryProvider = FutureProvider.autoDispose.family<
    List<Map<String, dynamic>>, ({String gymId, String playerUid})>((
  ref,
  key,
) {
  return ref.watch(adminRepositoryProvider).getPlayerCheckInHistory(
        gymId: key.gymId,
        playerUid: key.playerUid,
      );
});

/// Gym-wide check-ins within a date range. Key = (gymId, fromKey, toKey).
/// autoDispose for the same freshness reason as above.
final gymCheckInHistoryProvider = FutureProvider.autoDispose.family<
    List<Map<String, dynamic>>,
    ({String gymId, String fromKey, String toKey})>((ref, key) {
  return ref.watch(adminRepositoryProvider).getGymCheckInHistory(
        gymId: key.gymId,
        fromKey: key.fromKey,
        toKey: key.toKey,
      );
});

final superAdminMessagesProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
      return ref
          .watch(adminRepositoryProvider)
          .getSuperAdminMessagesStream(gymId);
    });
