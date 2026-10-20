import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/actor_stamp.dart';
import '../../../core/utils/gym_limits.dart';
import '../../../core/utils/payment_ledger.dart';
import '../../../core/utils/phone_utils.dart';
import '../../../core/utils/subscription_dates.dart';
import '../../auth/data/auth_repository.dart';
import '../../profile/data/body_data.dart';
import '../../user/models/user_model.dart';
import '../models/payment_record.dart';

class AddPlayerInput {
  final String firstName;
  final String lastName;
  final String email;
  final String password;
  final String phone;
  final DateTime dateOfBirth;
  final String assignedCoachName;
  final String? assignedCoachUid; // null → caller's own UID (coach flow)
  final double weight;
  final double height;
  final double bodyFat;
  final double muscleMass;
  final String goal;
  final String gender;
  final String fitnessLevel;
  final String trainingMode;
  final String subscriptionPlan;
  final DateTime subscriptionStart;
  final int durationMonths;
  final DateTime? subscriptionEnd; // if set, overrides the months-based calculation
  final double totalAmount;
  final double discountAmount;
  final double amountPaid;
  final String paymentMethod;
  final String? gymCode;

  const AddPlayerInput({
    required this.firstName,
    required this.lastName,
    required this.email,
    required this.password,
    required this.phone,
    required this.dateOfBirth,
    required this.assignedCoachName,
    this.assignedCoachUid,
    required this.weight,
    required this.height,
    required this.bodyFat,
    required this.muscleMass,
    required this.goal,
    required this.gender,
    required this.fitnessLevel,
    required this.trainingMode,
    required this.subscriptionPlan,
    required this.subscriptionStart,
    required this.durationMonths,
    this.subscriptionEnd,
    required this.totalAmount,
    required this.discountAmount,
    required this.amountPaid,
    required this.paymentMethod,
    this.gymCode,
  });
}

class CoachSentNotification {
  final String id;
  final String title;
  final String body;
  final String type;
  final List<String> targetNames;
  final int targetCount;
  final DateTime createdAt;

  const CoachSentNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.type,
    required this.targetNames,
    required this.targetCount,
    required this.createdAt,
  });

  factory CoachSentNotification.fromMap(String id, Map<String, dynamic> map) {
    return CoachSentNotification(
      id: id,
      title: map['title'] as String? ?? '',
      body: map['body'] as String? ?? '',
      type: map['type'] as String? ?? 'feedback',
      targetNames: List<String>.from(map['targetNames'] ?? const []),
      targetCount: (map['targetCount'] as num?)?.toInt() ?? 0,
      createdAt: _parseSafeDate(map['createdAt']) ?? DateTime.now(),
    );
  }

  static DateTime? _parseSafeDate(dynamic value) {
    if (value == null) return null;
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is double) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return null;
  }
}

class CoachRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  CoachRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;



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

  Future<String?> _resolveGymIdForAddPlayer(
    Map<String, dynamic>? currentUserData,
    String? inputGymCode,
  ) async {
    final fallbackGymId = (currentUserData?['gymId'] as String?)?.trim();
    final code = inputGymCode?.trim();
    if (code == null || code.isEmpty) return fallbackGymId;
    if (fallbackGymId == null || fallbackGymId.isEmpty) {
      throw Exception('Coach is not linked to a gym.');
    }

    if (code.toUpperCase().startsWith('GYM-')) {
      final gymDoc = await _firestore.collection('gyms').doc(code).get();
      if (!gymDoc.exists) throw Exception('Gym $code was not found.');
      if (gymDoc.id != fallbackGymId) {
        throw Exception('Gym code does not match your gym.');
      }
      final status = gymDoc.data()?['status'];
      if (status != null && status != 'active') {
        throw Exception('Gym $code is not active.');
      }
      return gymDoc.id;
    }

    final codeValue = int.tryParse(code) ?? code;
    final query = await _firestore
        .collection('gyms')
        .where('gymCode', isEqualTo: codeValue)
        .limit(1)
        .get();
    if (query.docs.isEmpty) {
      throw Exception('Gym code $code was not found.');
    }

    final gymDoc = query.docs.first;
    if (gymDoc.id != fallbackGymId) {
      throw Exception('Gym code does not match your gym.');
    }
    final status = gymDoc.data()['status'];
    if (status != null && status != 'active') {
      throw Exception('Gym code $code is not active.');
    }

    return gymDoc.id;
  }

  Future<void> addPlayer(AddPlayerInput input) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) throw Exception('Not logged in');

    final currentUserDoc = await _firestore
        .collection('users')
        .doc(currentUser.uid)
        .get();
    final currentUserData = currentUserDoc.data();
    final gymId = await _resolveGymIdForAddPlayer(
      currentUserData,
      input.gymCode,
    );
    if (gymId == null || gymId.isEmpty) {
      throw Exception('Coach is not linked to a gym.');
    }
    await assertGymRoomFor(gymId, 'player', db: _firestore);
    final coachName = input.assignedCoachName.trim().isNotEmpty
        ? input.assignedCoachName.trim()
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
        assignedCoachUid: input.assignedCoachUid ?? currentUser.uid,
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
      final resolvedGymCode = input.gymCode?.trim().isNotEmpty ?? false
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
        'assignedCoachUid': input.assignedCoachUid ?? currentUser.uid,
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
        'assignedCoachUid': input.assignedCoachUid ?? currentUser.uid,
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
        } catch (_) {/* leave rethrow of original error to surface */}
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

  int _ageFromDate(DateTime birthDate) {
    final now = DateTime.now();
    var age = now.year - birthDate.year;
    if (now.month < birthDate.month ||
        (now.month == birthDate.month && now.day < birthDate.day)) {
      age--;
    }
    return age;
  }

  String _dateText(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }

  Map<String, dynamic> _paymentHistoryData({
    required AddPlayerInput input,
    required DateTime endDate,
    required double amountRemaining,
    required String type,
    required String actorUid,
    required String gymId,
    required String playerUid,
    double? amountOverride,
  }) {
    return {
      'type': type,
      // gymId is what the owner's finance screen queries on — a payment
      // without it never shows up in the gym's revenue.
      'gymId': gymId,
      'playerUid': playerUid,
      'playerName':
          '${input.firstName.trim()} ${input.lastName.trim()}'.trim(),
      'registeredBy': actorUid,
      'createdAt': FieldValue.serverTimestamp(),
      'planName': input.subscriptionPlan,
      'amount': amountOverride ?? input.amountPaid,
      'totalAmount': input.totalAmount,
      'discountAmount': input.discountAmount,
      'amountRemaining': amountRemaining,
      'paymentMethod': input.paymentMethod,
      'paymentDate': FieldValue.serverTimestamp(),
      'startDate': Timestamp.fromDate(input.subscriptionStart),
      'endDate': subscriptionEndTimestamp(endDate),
      'durationDays': endDate.difference(input.subscriptionStart).inDays,
      'createdBy': actorUid,
    };
  }

  // Send a manual alert to a single player.
  // [type] drives the Cloud Function's FCM category and the deep-link route.
  // Common values: 'payment_reminder', 'subscription_alert', 'general'.
  Future<void> sendAlert(
    String targetUid,
    String title,
    String body, {
    String type = 'general',
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) return;

    final batch = _firestore.batch();

    // Notification doc → triggers onNotificationCreated Cloud Function, which
    // reads the player's fcmToken and sends the FCM push to their device.
    final notifRef = _firestore
        .collection('users')
        .doc(targetUid)
        .collection('notifications')
        .doc();

    batch.set(notifRef, {
      'title': title,
      'body': body,
      'type': type,
      'route': _routeForType(type),
      'read': false,
      'senderId': currentUser.uid,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Rate-limit stamp so Firestore rules enforce the 5-second cooldown.
    batch.update(_firestore.collection('users').doc(targetUid), {
      'lastNotifAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }

  Future<void> sendQuickNotification({
    required List<UserModel> targets,
    required String title,
    required String body,
    required String type,
  }) async {
    final currentUser = _auth.currentUser;
    if (currentUser == null) throw Exception('Not logged in');
    if (targets.isEmpty) throw Exception('Select at least one player.');

    final currentUserDoc = await _firestore
        .collection('users')
        .doc(currentUser.uid)
        .get();
    final currentUserData = currentUserDoc.data();
    final gymId = (currentUserData?['gymId'] as String?)?.trim();
    if (gymId == null || gymId.isEmpty) {
      throw Exception('Coach is not linked to a gym.');
    }

    final historyRef = _firestore.collection('coachNotifications').doc();
    final targetNames = targets.map(_displayName).toList();
    // Same reason as the roster above: read the id, not the field. Here the
    // throw would not be swallowed — it would surface as a failure to send a
    // notification the coach had already queued.
    final senderName = _displayName(
      UserModel.fromMap({...currentUserData!, 'uid': currentUserDoc.id}),
    );

    // Each target costs TWO writes (notification doc + lastNotifAt update),
    // and a Firestore batch is hard-capped at 500 operations. The old code put
    // everything in ONE batch, so selecting ~250+ players overflowed the cap
    // and the whole send threw — no notifications went out at all. We now split
    // the recipients into chunks small enough to stay well under 500 ops
    // (200 targets = 400 writes) and commit each chunk separately. The history
    // doc is written once, in the first chunk's batch.
    const chunkSize = 200;
    for (var start = 0; start < targets.length; start += chunkSize) {
      final end = (start + chunkSize < targets.length)
          ? start + chunkSize
          : targets.length;
      final chunk = targets.sublist(start, end);
      final batch = _firestore.batch();

      // History doc goes in the first batch only.
      if (start == 0) {
        batch.set(historyRef, {
          'gymId': gymId,
          'senderId': currentUser.uid,
          'senderName': senderName,
          'targetUids': targets.map((player) => player.uid).toList(),
          'targetNames': targetNames,
          'targetCount': targets.length,
          'type': type,
          'title': title,
          'body': body,
          'createdAt': FieldValue.serverTimestamp(),
        });
      }

      for (final player in chunk) {
        final notificationRef = _firestore
            .collection('users')
            .doc(player.uid)
            .collection('notifications')
            .doc();
        batch.set(notificationRef, {
          'gymId': gymId,
          'title': title,
          'body': body,
          'type': type,
          'route': _routeForType(
            type,
          ), // FCM deep-link: Cloud Function reads this
          'read': false,
          'senderId': currentUser.uid,
          'senderName': senderName,
          'historyId': historyRef.id,
          'createdAt': FieldValue.serverTimestamp(),
        });

        // Stamp lastNotifAt on the player's user doc so the Firestore security
        // rule can enforce the 5-second notification cooldown per recipient.
        // This prevents a coach from flooding a player with notifications.
        batch.update(_firestore.collection('users').doc(player.uid), {
          'lastNotifAt': FieldValue.serverTimestamp(),
        });
      }

      await batch.commit();
    }
  }

  /// Deletes one sent-notification history entry (from the "Sent by you"
  /// list). Only removes the coach's own history record — the notifications
  /// already delivered to players are separate docs and stay untouched.
  Future<void> deleteSentNotification(String notificationId) {
    return _firestore
        .collection('coachNotifications')
        .doc(notificationId)
        .delete();
  }

  /// Clears the coach's entire sent-notification history (batched).
  Future<void> clearSentNotifications(String uid) async {
    final col = _firestore
        .collection('coachNotifications')
        .where('senderId', isEqualTo: uid);
    while (true) {
      final snap = await col.limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snap.docs.length < 400) break;
    }
  }

  Stream<List<CoachSentNotification>> getSentNotifications(String? uid) {
    if (uid == null) return Stream.value([]);

    return _firestore
        .collection('coachNotifications')
        .where('senderId', isEqualTo: uid)
        .snapshots()
        .map((snapshot) {
          final items = snapshot.docs
              .map((doc) => CoachSentNotification.fromMap(doc.id, doc.data()))
              .toList();
          items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          return items;
        });
  }

  String _displayName(UserModel user) {
    final name = [user.firstName, user.lastName]
        .where((part) => part != null && part.trim().isNotEmpty)
        .map((part) => part!.trim())
        .join(' ');
    if (name.isNotEmpty) return name;
    return user.email.split('@').first;
  }

  // --- Finance & Subscription Methods ---

  Future<void> toggleAccountStatus(String uid, bool isActive) async {
    await _firestore.collection('users').doc(uid).update({
      'isActive': isActive,
      ...actorStamp(),
    });
  }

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

  // ── Training Plan ──────────────────────────────────────────────────────────

  /// Saves (or overwrites) a player's split setup from the coach side.
  /// Writes to users/{playerUid}/appData/split_setup — same path the player app reads.
  Future<void> savePlayerSplitSetup({
    required String playerUid,
    required int daysPerWeek,
    required String splitType,
    required List<String> trainingDays,
    required DateTime planStartDate,
  }) async {
    final setupData = {
      'daysPerWeek': daysPerWeek,
      'splitType': splitType,
      'trainingDays': trainingDays,
      'planStartDate': planStartDate.toIso8601String(),
      'swappedDates': <String, String>{},
    };

    await _firestore
        .collection('users')
        .doc(playerUid)
        .collection('appData')
        .doc('split_setup')
        .set({
      'setupData': setupData,
      'isComplete': true,
      'setByCoach': true,
      'updatedAt': FieldValue.serverTimestamp(),
      // mergeFields (NOT merge:true): setupData is a MAP — deep-merging it
      // kept stale keys from the previous schedule (old swappedDates entries,
      // customDayMuscles of removed days), so leftovers of the old plan bled
      // into the new one. Replace the field wholesale.
    }, SetOptions(mergeFields: [
      'setupData',
      'isComplete',
      'setByCoach',
      'updatedAt',
    ]));

    // ── Remap the coach plan onto the NEW training days ──────────────────────
    // A player on the coach's plan trains from coach_plan.days (keyed by
    // weekday), NOT from split_setup — so changing the schedule here used to
    // change nothing on the player's side: the workouts stayed glued to the
    // old weekdays. Move each assigned routine (in weekday order) onto the new
    // training days, and REPLACE 'days' wholesale so no stale weekday remains.
    final planRef = _firestore
        .collection('users')
        .doc(playerUid)
        .collection('appData')
        .doc('coach_plan');
    final planSnap = await planRef.get();
    final rawDays = planSnap.data()?['days'];
    debugPrint('[SplitSetup] coach_plan exists=${planSnap.exists}, '
        'days type=${rawDays.runtimeType}, '
        'old keys=${rawDays is Map ? rawDays.keys.toList() : 'n/a'}, '
        'new trainingDays=$trainingDays');
    if (rawDays is Map<String, dynamic> && rawDays.isNotEmpty) {
      const order = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
      int idx(String d) {
        final i = order.indexOf(d);
        return i < 0 ? 99 : i;
      }

      final oldDays = rawDays.keys.toList()
        ..sort((a, b) => idx(a).compareTo(idx(b)));
      final newDays = List<String>.from(trainingDays)
        ..sort((a, b) => idx(a).compareTo(idx(b)));

      final remapped = <String, dynamic>{};
      for (var i = 0; i < newDays.length && i < oldDays.length; i++) {
        final value = rawDays[oldDays[i]];
        if (value is! Map) continue;
        final routine = Map<String, dynamic>.from(value);
        routine['id'] = 'coach_${newDays[i].toLowerCase()}';
        remapped[newDays[i]] = routine;
      }

      debugPrint('[SplitSetup] remapped keys=${remapped.keys.toList()}');
      if (remapped.isNotEmpty) {
        await planRef.set({
          'days': remapped,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(mergeFields: ['days', 'updatedAt']));
        debugPrint('[SplitSetup] coach_plan days replaced successfully');
      }
    }
  }

  /// Reads a player's current split setup. Returns null if not set.
  Future<Map<String, dynamic>?> getPlayerSplitSetup(String playerUid) async {
    final doc = await _firestore
        .collection('users')
        .doc(playerUid)
        .collection('appData')
        .doc('split_setup')
        .get();
    final data = doc.data()?['setupData'];
    return data is Map<String, dynamic> ? data : null;
  }

  /// Maps a notification [type] to its GoRouter deep-link path.
  ///
  /// The Cloud Function (functions/src/index.ts) embeds this in the FCM
  /// message's data payload so the Flutter app can navigate directly to the
  /// relevant screen when the user taps the notification.
  static String _routeForType(String type) {
    switch (type) {
      case 'new_message':
        return '/dashboard';
      case 'payment_reminder':
        return '/dashboard';
      case 'subscription_alert':
        return '/dashboard';
      case 'community_comment':
      case 'community_like':
        return '/community';
      case 'feedback':
      case 'workout_plan':
      case 'reminder':
      default:
        return '/dashboard';
    }
  }
}

final coachRepositoryProvider = Provider((ref) => CoachRepository());

final coachMembersProvider = StreamProvider.autoDispose<List<UserModel>>((ref) {
  final user = ref.watch(currentUserModelProvider).asData?.value;
  if (user == null) return Stream.value([]);
  return ref.watch(coachRepositoryProvider).getMembers(user.uid, user.gymId);
});

final coachSentNotificationsProvider =
    StreamProvider.autoDispose<List<CoachSentNotification>>((ref) {
      final user = ref.watch(authStateProvider).asData?.value;
      if (user == null) return Stream.value([]);
      return ref.watch(coachRepositoryProvider).getSentNotifications(user.uid);
    });

final coachPaymentsProvider = StreamProvider.autoDispose
    .family<List<PaymentRecord>, String>((ref, uid) {
      return ref.watch(coachRepositoryProvider).getPaymentHistory(uid);
    });
