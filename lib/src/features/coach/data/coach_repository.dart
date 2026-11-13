import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/data/actor_stamp.dart';
import '../../../core/data/gym_limits.dart';
import '../../../core/data/gym_lookup.dart';
import '../../../core/data/payment_ledger.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/utils/role_utils.dart';
import '../../../core/utils/subscription_dates.dart';
import '../../auth/data/auth_repository.dart';
import '../../profile/data/body_data.dart';
import '../../user/data/user_repository.dart' show firestoreProvider;
import '../../user/models/user_model.dart';
import '../models/payment_record.dart';

part 'coach_repository/coach_models.dart';
part 'coach_repository/coach_notifications.dart';
part 'coach_repository/coach_training_plan.dart';
part 'coach_repository/functions.dart';
part 'coach_repository/coach_repository_provider.dart';
part 'coach_repository/coach_subscriptions.dart';

class CoachRepository {
  final FirebaseFirestore _firestore;

  final FirebaseAuth _auth;

  final FirebaseFunctions? _functionsOverride;

  CoachRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _functionsOverride = functions;

  /// Sets (or replaces) the next session a coach booked with [playerUid].
  Future<void> scheduleSession({
    required String playerUid,
    required DateTime sessionAt,
    required String note,
    String? coachUid,
  }) =>
      _firestore
          .collection('users')
          .doc(playerUid)
          .collection('appData')
          .doc('coach_session')
          .set({
        'sessionAt': Timestamp.fromDate(sessionAt),
        'note': note,
        'setByCoachUid': coachUid,
        'updatedAt': FieldValue.serverTimestamp(),
      });

  /// The temporary password a player was given, or null when there is none.
  ///
  /// It lives in users/{uid}/credentials/current (see firestore.rules), not
  /// on the user document, so it is read only when a screen shows it.
  Future<String?> getTemporaryPassword(String playerUid) async {
    final doc = await _firestore
        .collection('users')
        .doc(playerUid)
        .collection('credentials')
        .doc('current')
        .get();
    return doc.data()?['password'] as String?;
  }

  /// Sets a new password on [playerUid]'s account through the
  /// updatePlayerPassword function. Returns the email the player signs in
  /// with, when the function sends it back.
  Future<String?> setPlayerPassword({
    required String playerUid,
    required String newPassword,
    bool temporary = true,
  }) async {
    final result = await _functions.httpsCallable('updatePlayerPassword').call<dynamic>({
      'targetUid': playerUid,
      'newPassword': newPassword,
      'temporary': temporary,
    });
    return (result.data as Map?)?['authEmail'] as String?;
  }

  /// Whether [phoneKey] is free to give a player: false when another
  /// account already recovers with it.
  ///
  /// permission-denied means the number has a recovery record owned by
  /// another gym (the scoped accountRecovery rule blocks reading it), so it
  /// counts as taken.
  Future<bool> isRecoveryPhoneFree(String phoneKey) async {
    try {
      final doc =
          await _firestore.collection('accountRecovery').doc(phoneKey).get();
      return !doc.exists;
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  /// Sends one notification to every player of the calling coach. Returns
  /// how many players it reached.
  Future<int> broadcastToPlayers({
    required String title,
    required String body,
    required String type,
  }) async {
    final res = await _functions
        .httpsCallable('coachBroadcastToPlayers')
        .call<dynamic>({'title': title, 'body': body, 'type': type});
    final sent = (res.data as Map?)?['sent'];
    return sent is num ? sent.toInt() : 0;
  }

  Stream<List<UserModel>> getMembers(String uid, String? gymId) {
    final trimmedGym = gymId?.trim() ?? '';

    // A coach with no gymId cannot list members: every coach read is gated by
    // Firestore rules on same-gym (isSameGym), so the previous fallback — a
    // global `where(role == 'player')` query with no gymId filter, meant to be
    // narrowed client-side by registeredBy/assignedCoachUid — was rejected by
    // the rules outright and collapsed the ENTIRE list into a permission error
    // for that coach. Returning an empty list here fails soft instead; the
    // real remedy is making sure the coach account always carries a gymId
    // (set on creation in admin_repository/super_admin_service). The normal
    // path (gymId present) below is unchanged.
    if (trimmedGym.isEmpty) {
      return Stream.value(<UserModel>[]);
    }

    final query = _firestore
        .collection('users')
        .where('role', isEqualTo: 'player')
        .where('gymId', isEqualTo: trimmedGym);

    return query.snapshots().map((snapshot) {
      final members = snapshot.docs
          .where((doc) {
            // Skip soft-deleted players
            final data = doc.data();
            return data['deleted'] != true;
          })
          .map((doc) {
            try {
              // `uid` comes from the document id, not the field. The field is
              // only ever written equal to the id, but a document created
              // outside UserModel.toMap() (admin panel, Cloud Function, repair
              // script) can omit it — and fromMap casts it unguarded, so it
              // would throw. The catch below would then swallow the throw and
              // the player would simply be MISSING from their coach's roster,
              // with nothing logged anywhere.
              return UserModel.fromMap({...doc.data(), 'uid': doc.id});
            } catch (e) {
              return null;
            }
          })
          .where((m) => m != null)
          .cast<UserModel>()
          .toList();
      members.sort((a, b) => (b.createdAt).compareTo(a.createdAt));
      return members;
    });
  }

  Future<void> addPlayer(AddPlayerInput input) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) throw Exception('Not logged in');

    final currentUserDoc = await _firestore
        .collection('users')
        .doc(currentUser.uid)
        .get();
    final currentUserData = currentUserDoc.data();
    // The super admin belongs to no gym, so the target gym can't come from
    // their own account: it must be named explicitly (input.gymCode = the
    // gym's id or its club code), and the player is NOT assigned to the
    // super admin as their coach.
    final bySuperAdmin =
        AppRole.isSuperAdmin(currentUserData?['role'] as String?);
    final String? gymId;
    String? superAdminGymCode;
    if (bySuperAdmin) {
      final gym = await resolveGymByCode(_firestore, input.gymCode ?? '');
      if (gym == null) {
        throw Exception('Club code "${input.gymCode ?? ''}" was not found.');
      }
      gymId = gym.id;
      superAdminGymCode = gym.code;
    } else {
      gymId = await _resolveGymIdForAddPlayer(
        currentUserData,
        input.gymCode,
      );
    }
    if (gymId == null || gymId.isEmpty) {
      throw Exception('Coach is not linked to a gym.');
    }
    await assertGymRoomFor(gymId, 'player', db: _firestore);
    final assignedCoachUid = (input.assignedCoachUid?.trim().isNotEmpty ?? false)
        ? input.assignedCoachUid!.trim()
        : (bySuperAdmin ? null : currentUser.uid);
    if (bySuperAdmin && assignedCoachUid != null) {
      // Never link a player to a coach from another club.
      final coachDoc =
          await _firestore.collection('users').doc(assignedCoachUid).get();
      final coach = coachDoc.data();
      if (!coachDoc.exists ||
          (coach?['gymId'] as String?)?.trim() != gymId ||
          !AppRole.isPrivileged(coach?['role'] as String?)) {
        throw Exception('The chosen coach does not belong to this club.');
      }
    }
    final coachName = input.assignedCoachName.trim().isNotEmpty
        ? input.assignedCoachName.trim()
        : bySuperAdmin
            ? ''
            : [
                currentUserData?['firstName'] as String?,
                currentUserData?['lastName'] as String?,
              ].where((part) => part != null && part.trim().isNotEmpty).join(' ');
    final recoveryPhone = normalizePhone(input.phone);
    final recoveryRef = _firestore
        .collection('accountRecovery')
        .doc(phoneKey(recoveryPhone));
    // Phone-uniqueness pre-check. A permission-denied here means the number
    // already has a recovery record owned by ANOTHER gym (the scoped
    // accountRecovery rule only lets us read our own gym's records or a
    // non-existent one) — so the number is taken and must be rejected, same
    // as the exists() case.
    try {
      if ((await recoveryRef.get()).exists) {
        throw Exception('This phone number is already registered.');
      }
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw Exception('This phone number is already registered.');
      }
      rethrow;
    }

    FirebaseApp secondaryApp = await Firebase.initializeApp(
      name: 'AddPlayerApp_${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );

    try {
      final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
      final userCredential = await secondaryAuth.createUserWithEmailAndPassword(
        email: input.email.trim(),
        password: input.password,
      );

      final newUid = userCredential.user!.uid;
      final now = DateTime.now();
      await userCredential.user!.updateDisplayName(
        '${input.firstName.trim()} ${input.lastName.trim()}'.trim(),
      );
      final end = input.subscriptionEnd ??
          _addMonths(input.subscriptionStart, input.durationMonths);
      final amountRemaining =
          (input.totalAmount - input.discountAmount - input.amountPaid)
              .clamp(0, double.infinity)
              .toDouble();

      final newUser = UserModel(
        uid: newUid,
        email: input.email.trim().toLowerCase(),
        firstName: input.firstName.trim(),
        lastName: input.lastName.trim(),
        phone: recoveryPhone,
        gymId: gymId,
        role: 'player',
        weight: input.weight,
        height: input.height,
        bodyFat: input.bodyFat,
        muscleMass: input.muscleMass,
        goal: input.goal,
        gender: input.gender,
        dateOfBirth: input.dateOfBirth,
        fitnessLevel: input.fitnessLevel,
        trainingMode: input.trainingMode,
        assignedCoachUid: assignedCoachUid,
        assignedCoachName: coachName,
        subscriptionPlan: input.subscriptionPlan,
        discountAmount: input.discountAmount,
        paymentMethod: input.paymentMethod,
        // The plaintext value itself is NOT stored on this model/doc anymore
        // — see the users/{uid}/credentials/current write below. Only the
        // boolean flag lives here (drives the forced-password-change
        // redirect in app_router.dart).
        temporaryPasswordSet: true,
        authProvider: 'password',
        emailVerified: true,
        createdAt: now,
        updatedAt: now,
        subscriptionStart: input.subscriptionStart,
        subscriptionEnd: subscriptionEndOfDay(end),
        totalAmount: input.totalAmount,
        amountPaid: input.amountPaid,
        amountRemaining: amountRemaining,
        registeredBy: currentUser.uid,
      );

      final batch = _firestore.batch();
      final userRef = _firestore.collection('users').doc(newUid);
      final memberEmailRef = _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('memberEmails')
          .doc(input.email.trim().toLowerCase());
      final memberRef = _firestore
          .collection('gyms')
          .doc(gymId)
          .collection('members')
          .doc(newUid);
      final metricsRef = userRef.collection('metrics').doc('body_composition');
      final paymentRef = userRef.collection('payments').doc();
      // Plaintext temp password lives in its own locked-down subcollection
      // doc — readable only by gym staff (canManageGym()) or Super Admin,
      // never by the account owner's own "read my own doc" rule, and never
      // returned by bulk player-list queries against /users. See
      // firestore.rules users/{userId}/credentials/{docId} for the rule,
      // and change_password_screen.dart for where this gets deleted once
      // the player sets their real password.
      final credentialRef = userRef.collection('credentials').doc('current');
      final resolvedGymCode = bySuperAdmin
          ? superAdminGymCode
          : input.gymCode?.trim().isNotEmpty ?? false
              ? input.gymCode!.trim()
              : null;

      final hasPayment = input.amountPaid > 0;
      batch.set(userRef, {
        ...newUser.toMap(),
        'gymCode': resolvedGymCode,
        // Ties the amounts on this account to the payment written below
        // (firestore.rules → ledgerBacked()).
        if (hasPayment) 'lastPaymentId': paymentRef.id,
      }, SetOptions(merge: true));
      batch.set(credentialRef, {
        'password': input.password,
        'setAt': FieldValue.serverTimestamp(),
        'setBy': currentUser.uid,
      });
      batch.set(memberEmailRef, {
        'role': 'player',
        'status': 'active',
        'firstName': input.firstName.trim(),
        'lastName': input.lastName.trim(),
        'phone': recoveryPhone,
        'assignedCoachUid': assignedCoachUid,
        'assignedCoachName': coachName,
        'gymCode': resolvedGymCode,
        'addedBy': currentUser.uid,
        'addedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      batch.set(memberRef, {
        'uid': newUid,
        'email': input.email.trim().toLowerCase(),
        'gymId': gymId,
        'gymCode': resolvedGymCode,
        'role': 'player',
        'displayName': '${input.firstName.trim()} ${input.lastName.trim()}'
            .trim(),
        'phone': recoveryPhone,
        'status': 'active',
        'assignedCoachUid': assignedCoachUid,
        'assignedCoachName': coachName,
        'subscriptionPlan': input.subscriptionPlan,
        'subscriptionStart': Timestamp.fromDate(input.subscriptionStart),
        'subscriptionEnd': subscriptionEndTimestamp(end),
        'totalAmount': input.totalAmount,
        'discountAmount': input.discountAmount,
        'amountPaid': input.amountPaid,
        'amountRemaining': amountRemaining,
        'paymentMethod': input.paymentMethod,
        'joinedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      batch.set(metricsRef, {
        'userId': newUid,
        'weight': input.weight,
        'previousWeight': 0.0,
        'height': input.height,
        'previousHeight': 0.0,
        'bodyFat': input.bodyFat,
        'previousBodyFat': 0.0,
        'muscleMass': input.muscleMass,
        'previousMuscleMass': 0.0,
        'waist': 0.0,
        'previousWaist': 0.0,
        'initialWeight': input.weight,
        'age': _ageFromDate(input.dateOfBirth),
        'dateOfBirth': _dateText(input.dateOfBirth),
        'goal': canonicalBodyGoal(input.goal),
        // Both names: the player's app reads experienceLevel, the staff
        // lists fitnessLevel — writing one only is how a coach's level never
        // reached the player's plan.
        'fitnessLevel': canonicalBodyLevel(input.fitnessLevel),
        'experienceLevel': canonicalBodyLevel(input.fitnessLevel),
        'gender': input.gender,
        'trainingMode': input.trainingMode,
        'bmr': 0.0,
        'visceralFat': 0.0,
        'fatFreeMass': 0.0,
        'water': 0.0,
        'metabolicAge': 0.0,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      batch.set(recoveryRef, {
        'uid': newUid,
        'email': input.email.trim().toLowerCase(),
        'phone': recoveryPhone,
        'gymId': gymId,
        'role': 'player',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      // No money taken → no payment row (a 0 JD line in the finance list).
      if (hasPayment) {
        batch.set(
          paymentRef,
          _paymentHistoryData(
            input: input,
            endDate: end,
            amountRemaining: amountRemaining,
            type: 'player_added',
            actorUid: currentUser.uid,
            gymId: gymId,
            playerUid: newUid,
          ),
        );
      }

      try {
        await batch.commit();
      } catch (e) {
        // Firestore write failed AFTER the Auth account was already created.
        // Roll the account back so we don't leave an orphaned login whose
        // email stays permanently reserved (which would block the player — or
        // the coach retrying — from ever registering that email again, with
        // no way to fix it from inside the app). Best-effort: if this cleanup
        // itself fails, we still rethrow the ORIGINAL error so the coach sees
        // the real cause. Happy path is completely unchanged — this only runs
        // when the commit throws.
        try {
          await userCredential.user?.delete();
        } catch (caught) {
          logIgnoredError(caught, 'coach.coach_repository');
          /* leave rethrow of original error to surface */
        }
        rethrow;
      }
    } finally {
      await secondaryApp.delete();
    }
  }

  Future<void> updatePlayer({
    required String playerUid,
    required AddPlayerInput input,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) throw Exception('Not logged in');

    final currentUserDoc = await _firestore
        .collection('users')
        .doc(currentUser.uid)
        .get();
    final currentUserData = currentUserDoc.data();
    final gymId = (currentUserData?['gymId'] as String?)?.trim();
    if (gymId == null || gymId.isEmpty) {
      throw Exception('Coach is not linked to a gym.');
    }

    final playerRef = _firestore.collection('users').doc(playerUid);
    final playerDoc = await playerRef.get();
    final playerData = playerDoc.data();
    if (!playerDoc.exists ||
        (playerData?['role'] as String?) != 'player' ||
        (playerData?['gymId'] as String?)?.trim() != gymId) {
      throw Exception('Player is not linked to your gym.');
    }

    final coachName = input.assignedCoachName.trim().isNotEmpty
        ? input.assignedCoachName.trim()
        : [
            currentUserData?['firstName'] as String?,
            currentUserData?['lastName'] as String?,
          ].where((part) => part != null && part.trim().isNotEmpty).join(' ');
    // Honor the plan-derived end date when provided (same as addPlayer);
    // only fall back to the months-based calculation for custom durations.
    final end = input.subscriptionEnd ??
        _addMonths(input.subscriptionStart, input.durationMonths);
    final amountRemaining =
        (input.totalAmount - input.discountAmount - input.amountPaid)
            .clamp(0, double.infinity)
            .toDouble();
    final displayName = '${input.firstName.trim()} ${input.lastName.trim()}'
        .trim();
    final resolvedGymCode = input.gymCode?.trim().isNotEmpty ?? false
        ? input.gymCode!.trim()
        : null;

    final batch = _firestore.batch();
    final memberEmailRef = _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('memberEmails')
        .doc(
          (playerData?['email'] as String? ?? input.email).trim().toLowerCase(),
        );
    final memberRef = _firestore
        .collection('gyms')
        .doc(gymId)
        .collection('members')
        .doc(playerUid);
    final metricsRef = playerRef.collection('metrics').doc('body_composition');
    final recoveryPhone = normalizePhone(input.phone);
    final recoveryRef = _firestore
        .collection('accountRecovery')
        .doc(phoneKey(recoveryPhone));
    final paymentRef = playerRef.collection('payments').doc();
    final previousPaid = (playerData?['amountPaid'] as num?)?.toDouble() ?? 0.0;
    final previousTotal =
        (playerData?['totalAmount'] as num?)?.toDouble() ?? 0.0;
    final previousRemaining =
        (playerData?['amountRemaining'] as num?)?.toDouble() ?? 0.0;
    final paidDelta = input.amountPaid - previousPaid;
    // The amounts move (or are written for the first time) → the write needs
    // a ledger row with it; firestore.rules (ledgerBacked) checks for one.
    final moneyChanged =
        paidDelta != 0 ||
        input.totalAmount != previousTotal ||
        amountRemaining != previousRemaining ||
        !{'totalAmount', 'amountPaid', 'amountRemaining', 'discountAmount'}
            .every((k) => playerData?.containsKey(k) ?? false);
    final oldPhone = (playerData?['phone'] as String?)?.trim();
    final oldRecoveryKey = oldPhone == null || oldPhone.isEmpty
        ? null
        : phoneKey(normalizePhone(oldPhone));
    final newRecoveryKey = phoneKey(recoveryPhone);
    if (oldRecoveryKey != newRecoveryKey) {
      // A permission-denied here means the new number already belongs to
      // another gym's recovery record (the scoped accountRecovery rule blocks
      // reading it) — so it's taken, same as the exists()+different-uid case.
      try {
        final existingRecovery = await recoveryRef.get();
        if (existingRecovery.exists &&
            existingRecovery.data()?['uid'] != playerUid) {
          throw Exception('This phone number is already registered.');
        }
      } on FirebaseException catch (e) {
        if (e.code == 'permission-denied') {
          throw Exception('This phone number is already registered.');
        }
        rethrow;
      }
    }
    if (oldRecoveryKey != null && oldRecoveryKey != newRecoveryKey) {
      batch.delete(
        _firestore.collection('accountRecovery').doc(oldRecoveryKey),
      );
    }

    batch.set(playerRef, {
      'firstName': input.firstName.trim(),
      'lastName': input.lastName.trim(),
      'phone': recoveryPhone,
      'gymCode': resolvedGymCode,
      'weight': input.weight,
      'height': input.height,
      'bodyFat': input.bodyFat,
      'muscleMass': input.muscleMass,
      'goal': input.goal,
      'gender': input.gender,
      'dateOfBirth': Timestamp.fromDate(input.dateOfBirth),
      'fitnessLevel': input.fitnessLevel,
      'trainingMode': input.trainingMode,
      'assignedCoachUid': playerData?['assignedCoachUid'] ?? currentUser.uid,
      'assignedCoachName': coachName,
      'subscriptionPlan': input.subscriptionPlan,
      'discountAmount': input.discountAmount,
      'paymentMethod': input.paymentMethod,
      'subscriptionStart': Timestamp.fromDate(input.subscriptionStart),
      'subscriptionEnd': subscriptionEndTimestamp(end),
      'totalAmount': input.totalAmount,
      'amountPaid': input.amountPaid,
      'amountRemaining': amountRemaining,
      if (moneyChanged) 'lastPaymentId': paymentRef.id,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    batch.set(memberEmailRef, {
      'role': 'player',
      'status': 'active',
      'firstName': input.firstName.trim(),
      'lastName': input.lastName.trim(),
      'phone': recoveryPhone,
      'gymCode': resolvedGymCode,
      'assignedCoachUid': playerData?['assignedCoachUid'] ?? currentUser.uid,
      'assignedCoachName': coachName,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    batch.set(memberRef, {
      'uid': playerUid,
      'email': (playerData?['email'] as String? ?? input.email)
          .trim()
          .toLowerCase(),
      'gymId': gymId,
      'gymCode': resolvedGymCode,
      'role': 'player',
      'displayName': displayName,
      'phone': recoveryPhone,
      'status': 'active',
      'assignedCoachUid': playerData?['assignedCoachUid'] ?? currentUser.uid,
      'assignedCoachName': coachName,
      'subscriptionPlan': input.subscriptionPlan,
      'subscriptionStart': Timestamp.fromDate(input.subscriptionStart),
      'subscriptionEnd': subscriptionEndTimestamp(end),
      'totalAmount': input.totalAmount,
      'discountAmount': input.discountAmount,
      'amountPaid': input.amountPaid,
      'amountRemaining': amountRemaining,
      'paymentMethod': input.paymentMethod,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    batch.set(metricsRef, {
      'userId': playerUid,
      'weight': input.weight,
      'height': input.height,
      'bodyFat': input.bodyFat,
      'muscleMass': input.muscleMass,
      'age': _ageFromDate(input.dateOfBirth),
      'dateOfBirth': _dateText(input.dateOfBirth),
      'goal': canonicalBodyGoal(input.goal),
      'fitnessLevel': canonicalBodyLevel(input.fitnessLevel),
      'experienceLevel': canonicalBodyLevel(input.fitnessLevel),
      'gender': input.gender,
      'trainingMode': input.trainingMode,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    batch.set(recoveryRef, {
      'uid': playerUid,
      'email': (playerData?['email'] as String? ?? input.email)
          .trim()
          .toLowerCase(),
      'phone': recoveryPhone,
      'gymId': gymId,
      'role': 'player',
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    // Any change to the money writes one ledger row: the NEW money when more
    // was paid, otherwise an 'adjustment' (0 for a price/discount change, a
    // negative amount when the paid figure was corrected down). So the
    // period's payments add up to amountPaid, and every change has an author.
    if (moneyChanged) {
      batch.set(
        paymentRef,
        _paymentHistoryData(
          input: input,
          endDate: end,
          amountRemaining: amountRemaining,
          type: paidDelta > 0 ? 'payment_update' : 'adjustment',
          actorUid: currentUser.uid,
          gymId: gymId,
          playerUid: playerUid,
          amountOverride: paidDelta, // record only the NEW money, not total
        ),
      );
    }

    await batch.commit();
  }

  /// Adds [months] to [start], clamping the day to the last valid day of the
  /// target month. Plain `DateTime(y, m + months, day)` overflows into the
  /// following month whenever the target month is shorter than the start day
  /// (e.g. Jan 31 + 1 month → Mar 3 instead of Feb 28/29), silently gifting
  /// the player extra subscription days that compound on every renewal. This
  /// pins the end date to the intended day, or the month's last day if that
  /// day doesn't exist.
  static DateTime _addMonths(DateTime start, int months) {
    final total = start.month - 1 + months;
    final targetYear = start.year + (total ~/ 12);
    final targetMonth = (total % 12) + 1;
    // Day 0 of the following month == last day of the target month.
    final lastDay = DateTime(targetYear, targetMonth + 1, 0).day;
    final day = start.day < lastDay ? start.day : lastDay;
    return DateTime(targetYear, targetMonth, day);
  }

  Future<void> toggleAccountStatus(String uid, bool isActive) async {
    await _firestore.collection('users').doc(uid).update({
      'isActive': isActive,
      ...actorStamp(),
    });
  }
}
