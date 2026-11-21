import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/constants/app_constants.dart';
import '../models/user_model.dart';

// Normalizes to E.164 Jordan format (+962XXXXXXXXX) before storage — see
// normalizePhoneForStorage() in user_model.dart for why this matters.
// Duplicated here (not imported) to keep this file usable without pulling
// in the model in call sites that build their own update maps directly.
String? _normalizeRepoPhone(String? input) {
  if (input == null) return null;
  var v = input.trim().replaceAll(RegExp(r'[\s()-]'), '');
  if (v.isEmpty) return null;
  if (v.startsWith('00')) v = '+${v.substring(2)}';
  if (v.startsWith('+')) return v;
  if (v.startsWith('962')) return '+$v';
  if (v.startsWith('0')) return '+962${v.substring(1)}';
  return '+962$v';
}

final firestoreProvider = Provider<FirebaseFirestore>((ref) {
  return FirebaseFirestore.instance;
});

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(ref.watch(firestoreProvider));
});

class PendingGymIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? gymId) => state = gymId;
}

final pendingGymIdProvider = NotifierProvider<PendingGymIdNotifier, String?>(
  PendingGymIdNotifier.new,
);

class PendingGymCodeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? gymCode) => state = gymCode;
}

final pendingGymCodeProvider =
    NotifierProvider<PendingGymCodeNotifier, String?>(
      PendingGymCodeNotifier.new,
    );

class GymLookupResult {
  final String id;
  final String code;
  final String? name;

  const GymLookupResult({required this.id, required this.code, this.name});
}

class UserRepository {
  final FirebaseFirestore _firestore;

  UserRepository(this._firestore);

  /// The app-wide security switches in config/security, or null if unset.
  Future<Map<String, dynamic>?> getSecurityConfig() async =>
      (await _firestore.collection('config').doc('security').get()).data();

  CollectionReference<Map<String, dynamic>> get _users =>
      _firestore.collection('users');

  String emailKey(String email) => email.trim().toLowerCase();

  /// A number a user types on their OWN account is stamped phoneSelfSetAt
  /// (the rules require it): it isn't trusted for SMS password recovery until
  /// the account verifies it. Staff edits of a player's number are not.
  bool _isSelf(String uid) {
    try {
      return FirebaseAuth.instance.currentUser?.uid == uid;
    } catch (_) {
      return false; // Firebase not initialised (tests)
    }
  }

  Future<void> createUser(UserModel user) async {
    try {
      await _users.doc(user.uid).set(user.toMap());
      debugPrint('User created in Firestore: ${user.uid}');
    } catch (e) {
      debugPrint('Error creating user in Firestore: $e');
      rethrow;
    }
  }

  /// [onCreate] is written only when the document does not exist yet — the
  /// sign-up's consent (termsAccepted…) rides on the create, where the rules
  /// accept it, and never on a later update of an existing profile.
  Future<void> createOrUpdateUser(
    UserModel user, {
    Map<String, dynamic> onCreate = const {},
  }) async {
    try {
      final docRef = _users.doc(user.uid);
      final existingDoc = await docRef.get();
      final data = <String, dynamic>{
        'uid': user.uid,
        'email': user.email,
        'emailVerified': user.emailVerified,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (existingDoc.exists) {
        data.remove('createdAt');
      } else {
        data.addAll(onCreate);
      }
      if (user.firstName != null && user.firstName!.trim().isNotEmpty) {
        data['firstName'] = user.firstName!.trim();
      }
      if (user.lastName != null && user.lastName!.trim().isNotEmpty) {
        data['lastName'] = user.lastName!.trim();
      }
      if (user.phone != null && user.phone!.trim().isNotEmpty) {
        data['phone'] = _normalizeRepoPhone(user.phone);
        if (existingDoc.exists &&
            existingDoc.data()?['phone'] != data['phone'] &&
            _isSelf(user.uid)) {
          data['phoneSelfSetAt'] = FieldValue.serverTimestamp();
        }
      }
      if (user.gymId != null && user.gymId!.trim().isNotEmpty) {
        data['gymId'] = user.gymId!.trim();
      }
      if (user.role != null && user.role!.trim().isNotEmpty) {
        data['role'] = user.role!.trim();
      } else if (!existingDoc.exists) {
        // A brand-new document with no role given: a player. (A new document
        // always carries a gym now — AuthRepository refuses to create one
        // without — and the rules check the role against that gym's invite.)
        data['role'] = 'player';
      }
      if (user.photoUrl != null && user.photoUrl!.trim().isNotEmpty) {
        data['photoUrl'] = user.photoUrl!.trim();
      }
      if (user.authProvider != null && user.authProvider!.trim().isNotEmpty) {
        data['authProvider'] = user.authProvider!.trim();
      }
      await docRef.set(data, SetOptions(merge: true));
      debugPrint('User synced in Firestore: ${user.uid}');
    } catch (e) {
      debugPrint('Error syncing user in Firestore: $e');
      rethrow;
    }
  }

  Future<void> updateProfileData({
    required String uid,
    String? firstName,
    String? lastName,
    String? phone,
    String? gymId,
    String? role,
    String? photoUrl,
    String? authProvider,
    bool? emailVerified,
  }) async {
    try {
      final updates = <String, dynamic>{
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (firstName != null && firstName.trim().isNotEmpty) {
        updates['firstName'] = firstName.trim();
      }
      if (lastName != null && lastName.trim().isNotEmpty) {
        updates['lastName'] = lastName.trim();
      }
      if (phone != null && phone.trim().isNotEmpty) {
        updates['phone'] = _normalizeRepoPhone(phone);
        if (_isSelf(uid)) {
          final current = await _users.doc(uid).get();
          if (current.data()?['phone'] != updates['phone']) {
            updates['phoneSelfSetAt'] = FieldValue.serverTimestamp();
          }
        }
      }
      if (gymId != null && gymId.trim().isNotEmpty) {
        updates['gymId'] = gymId.trim();
      }
      if (role != null && role.trim().isNotEmpty) {
        updates['role'] = role.trim();
      }
      if (photoUrl != null && photoUrl.trim().isNotEmpty) {
        updates['photoUrl'] = photoUrl.trim();
      }
      if (authProvider != null && authProvider.trim().isNotEmpty) {
        updates['authProvider'] = authProvider.trim();
      }
      if (emailVerified != null) {
        updates['emailVerified'] = emailVerified;
      }

      await _users.doc(uid).set(updates, SetOptions(merge: true));
      debugPrint('Profile data updated for: $uid');
    } catch (e) {
      debugPrint('Error updating profile data: $e');
      rethrow;
    }
  }

  Future<void> updateOnboardingData({
    required String uid,
    String? gymId,
    String? role,
  }) {
    return updateProfileData(uid: uid, gymId: gymId, role: role);
  }

  Future<void> updateLastLogin(String uid) async {
    try {
      final device = await _readDeviceModel();
      await _users.doc(uid).set({
        'lastLogin': FieldValue.serverTimestamp(),
        'deviceInfo': device,
        'appVersion': kAppVersion,
      }, SetOptions(merge: true));
      debugPrint('Updated last login for user: $uid');
    } catch (e) {
      debugPrint('Error updating last login: $e');
    }
  }

  /// Best-effort real device model. Falls back to the platform name.
  Future<String> _readDeviceModel() async {
    if (kIsWeb) return 'Web Browser';
    try {
      final info = DeviceInfoPlugin();
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = await info.iosInfo;
        return ios.utsname.machine; // e.g. "iPhone16,1"
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final a = await info.androidInfo;
        return '${a.manufacturer} ${a.model}'.trim(); // e.g. "samsung SM-S911B"
      }
    } catch (e) {
      logIgnoredError(e, 'user_repository.readDeviceModel');
    }
    return defaultTargetPlatform.name;
  }

  Future<void> updateFcmToken(String uid, String? token) async {
    try {
      if (token == null || token.isEmpty) {
        await _users.doc(uid).update({
          'fcmToken': FieldValue.delete(),
        });
        return;
      }
      await _users.doc(uid).set({
        'fcmToken': token,
        'fcmTokenUpdatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Error saving FCM token: $e');
    }
  }

  Future<GymLookupResult?> findGymByCode(String gymCode) async {
    try {
      final normalizedCode = gymCode.trim();
      if (normalizedCode.isEmpty) return null;

      // Try int first, then string — handles both storage types in Firestore
      final candidates = <Object>[
        if (int.tryParse(normalizedCode) != null) int.parse(normalizedCode),
        normalizedCode,
      ];

      for (final codeValue in candidates) {
        try {
          final query = await _firestore
              .collection('gyms')
              .where('gymCode', isEqualTo: codeValue)
              .limit(1)
              .get()
              .timeout(const Duration(seconds: 10));

          if (query.docs.isNotEmpty) {
            final doc  = query.docs.first;
            final data = doc.data();
            final status = data['status'];
            // Accept gyms with no status field, or status == 'active'
            if (status != null && status != 'active') return null;
            return GymLookupResult(
              id:   doc.id,
              code: normalizedCode,
              name: data['name'] as String?,
            );
          }
        } catch (e) {
          // Log per-attempt errors but continue to next candidate type.
          debugPrint('findGymByCode attempt ($codeValue / ${codeValue.runtimeType}): $e');
        }
      }

      // Last resort: direct document get in case gymCode == document ID.
      try {
        final doc = await _firestore
            .collection('gyms')
            .doc(normalizedCode)
            .get()
            .timeout(const Duration(seconds: 10));
        if (doc.exists) {
          final data = doc.data()!;
          final status = data['status'];
          if (status != null && status != 'active') return null;
          return GymLookupResult(
            id:   doc.id,
            code: normalizedCode,
            name: data['name'] as String?,
          );
        }
      } catch (e) {
        debugPrint('findGymByCode direct-id attempt ($normalizedCode): $e');
      }

      return null;
    } catch (e) {
      debugPrint('findGymByCode outer error: $e');
      return null;
    }
  }

  Future<bool> gymExists(String gymId) async {
    try {
      final normalizedGymId = gymId.trim();
      if (normalizedGymId.isEmpty) return false;

      final doc = await _firestore
          .collection('gyms')
          .doc(normalizedGymId)
          .get();
      final data = doc.data();
      return doc.exists &&
          (data?['status'] == null || data?['status'] == 'active');
    } catch (e) {
      debugPrint('Error checking gym: $e');
      return false;
    }
  }

  /// The role [gymId] allowed [email] to join as (its memberEmails entry),
  /// or null when there is no active entry or it can't be read yet (the rules
  /// only let a user read their own entry once their email is verified).
  Future<String?> gymInviteRole({
    required String gymId,
    required String email,
  }) async {
    final g = gymId.trim();
    final e = emailKey(email);
    if (g.isEmpty || e.isEmpty) return null;
    try {
      final doc = await _firestore
          .collection('gyms')
          .doc(g)
          .collection('memberEmails')
          .doc(e)
          .get();
      final data = doc.data();
      if (!doc.exists || data == null) return null;
      final status = data['status'];
      if (status != null && status != 'active') return null;
      final role = (data['role'] as String?)?.trim();
      return (role == null || role.isEmpty) ? null : role;
    } catch (err) {
      debugPrint('Error reading gym invite role: $err');
      return null;
    }
  }

  Future<bool> gymAllowsEmail({
    required String gymId,
    required String email,
    String? role,
  }) async {
    try {
      final normalizedGymId = gymId.trim();
      final normalizedEmail = emailKey(email);
      if (normalizedGymId.isEmpty || normalizedEmail.isEmpty) return false;

      final doc = await _firestore
          .collection('gyms')
          .doc(normalizedGymId)
          .collection('memberEmails')
          .doc(normalizedEmail)
          .get();
      final data = doc.data();
      final allowedRole = data?['role'] as String?;
      return doc.exists &&
          (data?['status'] == null || data?['status'] == 'active') &&
          (role == null ||
              role.trim().isEmpty ||
              allowedRole == null ||
              allowedRole == role.trim());
    } catch (e) {
      debugPrint('Error checking gym member email: $e');
      return false;
    }
  }

  Future<void> linkUserToGymMembership({
    required String uid,
    required String gymId,
    required String email,
    String? role,
    String? firstName,
    String? lastName,
    String? phone,
  }) async {
    final normalizedGymId = gymId.trim();
    final normalizedEmail = emailKey(email);
    if (normalizedGymId.isEmpty || normalizedEmail.isEmpty) return;

    final displayName = [
      firstName?.trim(),
      lastName?.trim(),
    ].where((part) => part != null && part.isNotEmpty).join(' ');

    // Keep the members mirror's phone in sync too (M1). This method already
    // runs on every profile save, so previously only displayName/role were
    // mirrored while an edited phone stayed stale in the members list.
    // _normalizeRepoPhone returns String? — coalesce so this stays non-null.
    final normalizedPhone = (phone == null || phone.trim().isEmpty)
        ? ''
        : (_normalizeRepoPhone(phone) ?? '');

    await _firestore
        .collection('gyms')
        .doc(normalizedGymId)
        .collection('members')
        .doc(uid)
        .set({
          'uid': uid,
          'email': normalizedEmail,
          'gymId': normalizedGymId,
          if (role != null && role.trim().isNotEmpty) 'role': role.trim(),
          if (displayName.isNotEmpty) 'displayName': displayName,
          if (normalizedPhone.isNotEmpty) 'phone': normalizedPhone,
          'status': 'active',
          'joinedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
  }

  Future<void> ensureDefaultBodyMetrics(String uid) async {
    final docRef = _users
        .doc(uid)
        .collection('metrics')
        .doc('body_composition');
    final existingDoc = await docRef.get();
    if (existingDoc.exists) return;

    await docRef.set({
      'userId': uid,
      'weight': 0.0,
      'previousWeight': 0.0,
      'height': 0.0,
      'previousHeight': 0.0,
      'bodyFat': 0.0,
      'previousBodyFat': 0.0,
      'muscleMass': 0.0,
      'previousMuscleMass': 0.0,
      'waist': 0.0,
      'previousWaist': 0.0,
      'initialWeight': 0.0,
      'age': 0,
      'dateOfBirth': '',
      'goal': '',
      'gender': '',
      'bmr': 0.0,
      'visceralFat': 0.0,
      'fatFreeMass': 0.0,
      'water': 0.0,
      'metabolicAge': 0.0,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Adds an in-app notification to [uid]'s inbox. [data] holds the title,
  /// body, type and route; read and createdAt are filled in here when
  /// [data] does not set them.
  Future<void> sendInAppNotification(String uid, Map<String, dynamic> data) =>
      _firestore.collection('users').doc(uid).collection('notifications').add({
        'read': false,
        'createdAt': FieldValue.serverTimestamp(),
        ...data,
      });

  CollectionReference<Map<String, dynamic>> _inbox(String uid) =>
      _firestore.collection('users').doc(uid).collection('notifications');

  /// gyms/{gymId}'s fields, live: null when it does not exist.
  Stream<Map<String, dynamic>?> watchGymDoc(String gymId) =>
      _firestore.collection('gyms').doc(gymId).snapshots().map((d) => d.data());

  /// Asks the super admin for a PRO feature. One document per uid and
  /// feature, so asking again updates the same request.
  Future<void> requestProFeature({
    required String uid,
    required String feature,
    String? gymId,
    String? displayName,
  }) =>
      _firestore.collection('proRequests').doc('${uid}_$feature').set({
        'uid': uid,
        'feature': feature,
        'gymId': gymId,
        'displayName': displayName,
        'status': 'pending',
        'requestedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

  /// [uid]'s latest [limit] notifications, newest first, as (id, fields).
  Stream<List<({String id, Map<String, dynamic> data})>> watchNotifications(
    String uid, {
    int limit = 50,
  }) =>
      _inbox(uid)
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((s) => [for (final d in s.docs) (id: d.id, data: d.data())]);

  /// Marks notification [id] in [uid]'s inbox as read.
  Future<void> markNotificationRead(String uid, String id) =>
      _inbox(uid).doc(id).update({'read': true});

  /// Deletes notification [id] from [uid]'s inbox.
  Future<void> deleteNotification(String uid, String id) =>
      _inbox(uid).doc(id).delete();

  /// Deletes every notification in [uid]'s inbox, 400 per batch.
  Future<void> clearNotifications(String uid) async {
    while (true) {
      final snap = await _inbox(uid).limit(400).get();
      if (snap.docs.isEmpty) break;
      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
      if (snap.docs.length < 400) break;
    }
  }

  /// [uid]'s user document as stored, or null when there is none.
  Future<Map<String, dynamic>?> getUserDoc(String uid) async =>
      (await _firestore.collection('users').doc(uid).get()).data();

  /// Whether [uid] has a user document.
  Future<bool> userExists(String uid) async =>
      (await _firestore.collection('users').doc(uid).get()).exists;

  /// Merges [fields] into [uid]'s user document, creating it if needed.
  Future<void> mergeUser(String uid, Map<String, dynamic> fields) =>
      _firestore.collection('users').doc(uid).set(fields, SetOptions(merge: true));

  /// gyms/{gymId}'s fields, read once: null when it does not exist.
  Future<Map<String, dynamic>?> getGymDoc(String gymId) async =>
      (await _firestore.collection('gyms').doc(gymId).get()).data();

  /// Writes [fields] onto [uid]'s user document, which must exist.
  Future<void> updateUser(String uid, Map<String, dynamic> fields) =>
      _firestore.collection('users').doc(uid).update(fields);

  /// Records that [uid] accepted the terms of use, version [version].
  Future<void> acceptTerms(String uid, String version) =>
      _firestore.collection('users').doc(uid).set({
        'termsAccepted': true,
        'termsAcceptedAt': FieldValue.serverTimestamp(),
        'termsVersion': version,
      }, SetOptions(merge: true));

  /// After [uid] set their own password: drops the temporary-password flag
  /// and the stored plaintext, which would now be wrong.
  ///
  /// The isolated record (users/{uid}/credentials/current, delete-only for
  /// its owner in firestore.rules) is removed best effort: the flag alone
  /// already stops the app treating the password as temporary.
  Future<void> clearTemporaryPassword(String uid) async {
    await _firestore.collection('users').doc(uid).update({
      'temporaryPasswordSet': false,
      'temporaryPassword': FieldValue.delete(),
    });
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('credentials')
          .doc('current')
          .delete();
    } catch (e, st) {
      reportSilentError(e, st, 'auth.changePassword.clearCredentials');
    }
  }

  Future<UserModel?> getUser(String uid) async {
    try {
      final doc = await _users.doc(uid).get();
      if (doc.exists && doc.data() != null) {
        return UserModel.fromMap(_withId(doc));
      }
      return null;
    } catch (e) {
      debugPrint('Error getting user: $e');
      return null;
    }
  }

  /// The document's own data with `uid` forced to the document id.
  ///
  /// WHY NOT JUST READ THE FIELD
  /// ───────────────────────────
  /// `UserModel.fromMap` does `map['uid'] as String` — an unguarded cast, so a
  /// document whose `uid` field is missing throws instead of parsing. The field
  /// is redundant anyway: it is only ever written equal to the document id, and
  /// the id is right here, guaranteed present, and cannot disagree with itself.
  ///
  /// This is not defensive decoration. Documents without the field reach this
  /// code: anything created outside `UserModel.toMap()` (the super-admin panel,
  /// a Cloud Function, a repair script) may omit it, and a local cache entry
  /// from an in-flight partial write carries only the fields being written.
  /// Reading the id instead means none of those can crash the stream that the
  /// router and every screen depend on.
  Map<String, dynamic> _withId(DocumentSnapshot<Map<String, dynamic>> doc) => {
        ...doc.data()!,
        'uid': doc.id,
      };

  /// Real-time stream of a user document — used by [currentUserModelProvider].
  Stream<UserModel?> watchUser(String uid) {
    return _users.doc(uid).snapshots().map((doc) {
      if (doc.exists && doc.data() != null) {
        return UserModel.fromMap(_withId(doc));
      }
      return null;
    });
  }

  /// Returns true if the gym exists and its [isActive] field is not false.
  /// Defaults to true on any error or if the gym doc does not exist yet,
  /// so we never accidentally block users during transient network issues.
  Future<bool> isGymActive(String gymId) async {
    try {
      final normalizedId = gymId.trim();
      if (normalizedId.isEmpty) return true;
      final doc =
          await _firestore.collection('gyms').doc(normalizedId).get();
      if (!doc.exists) return true; // gym not found → don't block
      final isActive = doc.data()?['isActive'];
      return isActive != false; // null or true → active
    } catch (e) {
      debugPrint('Error checking gym active status: $e');
      return true; // on any error → don't block sign-in
    }
  }

  Future<bool> userBelongsToGym({
    required String uid,
    required String gymId,
  }) async {
    try {
      final normalizedGymId = gymId.trim();
      final doc = await _firestore.collection('gyms').doc(normalizedGymId).collection('members').doc(uid).get();
      if (doc.exists && doc.data()?['status'] == 'active') return true;
    } catch (e, st) {
      reportSilentError(e, st, 'user.gymMembership.members');
    }

    final user = await getUser(uid);
    final userGymId = user?.gymId?.trim();
    if (userGymId == null || userGymId.isEmpty) return false;
    
    if (userGymId == gymId.trim()) return true;
    
    try {
      final gymDoc = await _firestore.collection('gyms').doc(gymId.trim()).get();
      if (gymDoc.exists) {
        final code = gymDoc.data()?['gymCode']?.toString();
        // Only "the user's gym is stored as this gym's CODE" (older
        // documents). The old second half — `code == gymId` — compared the gym
        // with ITSELF: every gym whose gymCode equals its document id (which
        // is how admin_repository creates them) passed it, so any account of
        // any club signed in under any other club's code.
        if (code != null && userGymId == code) return true;
      }
    } catch (e, st) {
      reportSilentError(e, st, 'user.gymMembership.userDoc');
    }
    return false;
  }
}

