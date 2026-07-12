import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class GymCreationResult {
  final String gymId;
  final String gymName;
  final String adminEmail;
  final String adminPassword;
  final String adminUid;

  const GymCreationResult({
    required this.gymId,
    required this.gymName,
    required this.adminEmail,
    required this.adminPassword,
    required this.adminUid,
  });
}

class SuperAdminService {
  final FirebaseFirestore _db;

  const SuperAdminService(this._db);

  // ── Helpers ──────────────────────────────────────────────────────────────

  String generatePassword() {
    const chars =
        'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789@#!';
    final rng = Random.secure();
    return List.generate(12, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  String generateGymId() {
    // 6-digit ID based on timestamp
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    return ts.substring(ts.length - 6);
  }

  String _normalizePhone(String input) {
    var v = input.trim();
    if (v.startsWith('+')) return v;
    v = v.replaceAll(RegExp(r'\D'), '');
    if (v.startsWith('0')) return '+962${v.substring(1)}';
    if (v.startsWith('962')) return '+$v';
    return '+962$v';
  }

  String _phoneKey(String phone) => phone.replaceAll(RegExp(r'\D'), '');

  // ── Create Firebase Auth user via secondary app ───────────────────────────
  // Uses a secondary FirebaseApp instance so the current super admin session
  // is not affected (createUserWithEmailAndPassword would otherwise sign out
  // the current user on a single app instance).

  // Returns BOTH the new uid and the still-signed-in secondary User, so the
  // caller can roll the account back (user.delete()) if the Firestore writes
  // that follow fail. The caller is responsible for signing the secondary
  // app out once it's done (success or failure) — see createGym's finally.
  //
  // Previously this signed the secondary app out immediately and returned only
  // the uid, which meant a failed Firestore write left an orphaned Auth
  // account whose email stayed reserved forever ("email already in use") with
  // no way to fix it from the app. Keeping the session open until the batch
  // commits lets us clean it up, same pattern as coach_repository.addPlayer.
  Future<({String uid, User user, FirebaseAuth auth})> _createAuthUser({
    required String email,
    required String password,
    required String displayName,
  }) async {
    const secondaryName = 'nexus_sa_secondary';
    FirebaseApp secondaryApp;

    try {
      secondaryApp = Firebase.app(secondaryName);
    } catch (_) {
      secondaryApp = await Firebase.initializeApp(
        name: secondaryName,
        options: Firebase.app().options,
      );
    }

    final secondaryAuth = FirebaseAuth.instanceFor(app: secondaryApp);
    final credential = await secondaryAuth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    await credential.user?.updateDisplayName(displayName);
    return (
      uid: credential.user!.uid,
      user: credential.user!,
      auth: secondaryAuth,
    );
  }

  // ── Main: create a full gym with admin ──────────────────────────────────

  Future<GymCreationResult> createGym({
    required String gymName,
    required String gymCity,
    required String gymId,
    required String adminFirstName,
    required String adminLastName,
    required String adminEmail,
    required String adminPhone,
    required String adminPassword,
    required String superAdminUid,
  }) async {
    final normalizedEmail = adminEmail.trim().toLowerCase();
    final normalizedPhone =
        adminPhone.trim().isEmpty ? '' : _normalizePhone(adminPhone.trim());
    final displayName =
        '${adminFirstName.trim()} ${adminLastName.trim()}'.trim();

    // O2: reject a gymId that already exists BEFORE creating anything. The
    // writes below use set(), which would otherwise silently overwrite an
    // existing gym (wiping its name/owner/settings and orphaning all of its
    // coaches and players). generateGymId() can collide, and the id field is
    // hand-editable on the create screen, so this guard is essential.
    final existingGym = await _db.collection('gyms').doc(gymId).get();
    if (existingGym.exists) {
      throw Exception(
          'معرّف النادي "$gymId" مستخدم بالفعل — اختر رقماً آخر.');
    }

    // 1. Firebase Auth user (secondary app). Kept signed in on the secondary
    //    app until the Firestore batch below commits, so we can roll it back
    //    on failure (see catch) instead of leaking an orphaned account.
    final created = await _createAuthUser(
      email: normalizedEmail,
      password: adminPassword,
      displayName: displayName,
    );
    final uid = created.uid;

    try {
      // 2–7. All gym/owner documents in ONE atomic batch — either every doc
      // is written or none is. This closes the "gym exists but owner can't
      // log in because memberEmails never got written" half-created state.
      final gymRef = _db.collection('gyms').doc(gymId);
      final batch = _db.batch();

      // 2. Gym document
      // NOTE: this doc is publicly readable (get/list — see firestore.rules) so
      // the pre-login onboarding screen can look up a gym by code. Never add
      // owner PII (email, phone, etc.) to it — see step 2b below.
      batch.set(gymRef, {
        'id': gymId,
        'gymCode': gymId,
        'name': gymName.trim(),
        'city': gymCity.trim(),
        'ownerId': uid,
        'createdBy': superAdminUid,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'isActive': true,
        'plan': 'standard',
      });

      // 2b. Owner PII — private subcollection, super-admin-only (see rules).
      batch.set(
        gymRef.collection('private').doc('owner'),
        {'ownerEmail': normalizedEmail},
      );

      // 3. Admin Firestore user doc
      // emailVerified:true in Firestore so login bypass works (isPrelinkedVerifiedUser)
      batch.set(_db.collection('users').doc(uid), {
        'uid': uid,
        'email': normalizedEmail,
        'firstName': adminFirstName.trim(),
        'lastName': adminLastName.trim(),
        'phone': normalizedPhone,
        'gymId': gymId,
        'gymCode': gymId,
        'role': 'owner',
        'isActive': true,
        'emailVerified': true,
        'authProvider': 'password',
        'temporaryPasswordSet': false,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      // 4. memberEmails (auth gate for signup)
      batch.set(
        gymRef.collection('memberEmails').doc(normalizedEmail),
        {
          'role': 'owner',
          'status': 'active',
          'firstName': adminFirstName.trim(),
          'lastName': adminLastName.trim(),
          'phone': normalizedPhone,
          'addedBy': superAdminUid,
          'addedAt': FieldValue.serverTimestamp(),
        },
      );

      // 5. members
      batch.set(
        gymRef.collection('members').doc(uid),
        {
          'uid': uid,
          'email': normalizedEmail,
          'gymId': gymId,
          'role': 'owner',
          'displayName': displayName,
          'status': 'active',
          'joinedAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );

      // 6. accountRecovery/{phoneKey} — enables phone-based password recovery
      // for the new owner, same as coaches/players get on creation. Without
      // this, gym owners created here have never had phone recovery working
      // at all since account creation.
      if (normalizedPhone.isNotEmpty) {
        final recoveryKey = _phoneKey(normalizedPhone);
        batch.set(
          _db.collection('accountRecovery').doc(recoveryKey),
          {
            'uid': uid,
            'email': normalizedEmail,
            'phone': normalizedPhone,
            'gymId': gymId,
            'role': 'owner',
            'updatedAt': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }

      await batch.commit();
    } catch (e) {
      // Firestore batch failed AFTER the Auth account was created — roll the
      // account back so its email isn't reserved forever with no gym behind
      // it. Best-effort: if the delete itself fails we still rethrow the
      // ORIGINAL error so the super admin sees the real cause.
      try {
        await created.user.delete();
      } catch (_) {/* leave rethrow of original error to surface */}
      rethrow;
    } finally {
      // Always release the secondary session, success or failure.
      try {
        await created.auth.signOut();
      } catch (_) {}
    }

    return GymCreationResult(
      gymId: gymId,
      gymName: gymName.trim(),
      adminEmail: normalizedEmail,
      adminPassword: adminPassword,
      adminUid: uid,
    );
  }

  // ── Streams ──────────────────────────────────────────────────────────────

  Stream<List<Map<String, dynamic>>> getGymsStream() {
    return _db
        .collection('gyms')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map(
          (snap) =>
              snap.docs.map((d) => {'id': d.id, ...d.data()}).toList(),
        );
  }

  Future<int> getGymMemberCount(String gymId) async {
    final snap =
        await _db.collection('gyms').doc(gymId).collection('members').get();
    return snap.size;
  }

  /// Toggles platform commission for a gym. ON (true, default) = the gym must
  /// pay commission via Stripe on player add/subscription; OFF = free. The gym
  /// list streams this field, so the change is reflected instantly.
  Future<void> setGymCommission(String gymId, bool enabled) async {
    await _db.collection('gyms').doc(gymId).set({
      'commissionEnabled': enabled,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// All messages ever sent by Super Admin across all gyms (collectionGroup).
  Stream<List<Map<String, dynamic>>> getSentMessagesStream() {
    return _db
        .collectionGroup('super_admin_messages')
        .snapshots()
        .map((snap) {
          final docs = snap.docs
              .map((d) => {'id': d.id, ...d.data()})
              .toList();
          // Sort in-memory (avoids needing a Firestore composite index)
          docs.sort((a, b) {
            final ta = (a['sentAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
            final tb = (b['sentAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
            return tb.compareTo(ta);
          });
          return docs;
        });
  }

  // ── Send message to a gym owner ─────────────────────────────────────────────

  /// Writes to gyms/{gymId}/super_admin_messages AND users/{ownerUid}/notifications
  Future<void> sendMessageToGym({
    required String gymId,
    required String gymName,
    required String ownerUid,
    required String title,
    required String body,
    required String type, // 'info' | 'warning' | 'alert' | 'update'
    required String superAdminUid,
  }) async {
    final batch = _db.batch();
    final now = FieldValue.serverTimestamp();

    // 1. Inbox message in gym's super_admin_messages
    final msgRef = _db
        .collection('gyms')
        .doc(gymId)
        .collection('super_admin_messages')
        .doc();
    batch.set(msgRef, {
      'title':          title,
      'body':           body,
      'type':           type,
      'gymId':          gymId,
      'gymName':        gymName,
      'senderUid':      superAdminUid,
      'senderRole':     'super_admin',
      'read':           false,
      'sentAt':         now,
    });

    // 2. Push to owner's notifications subcollection
    if (ownerUid.isNotEmpty) {
      final notifRef = _db
          .collection('users')
          .doc(ownerUid)
          .collection('notifications')
          .doc();
      batch.set(notifRef, {
        'title':     title,
        'body':      body,
        'type':      'super_admin_message',
        'senderId':  superAdminUid,
        'gymId':     gymId,
        'isRead':    false,
        'createdAt': now,
      });
    }

    await batch.commit();
  }

  /// Broadcast to all gyms at once.
  ///
  /// O5: was a sequential `for … await`, one network round-trip per gym — slow
  /// with many gyms, and a failure mid-loop left the broadcast half-sent with
  /// no way to know which gyms got it. Each gym's write is independent (its own
  /// batch in sendMessageToGym), so they're fired in parallel with Future.wait.
  /// eagerError:false lets the rest still send even if one gym fails, and the
  /// failing gyms are collected and rethrown so the caller can surface them.
  Future<void> broadcastToAllGyms({
    required List<Map<String, dynamic>> gyms,
    required String title,
    required String body,
    required String type,
    required String superAdminUid,
  }) async {
    final failed = <String>[];

    await Future.wait(
      gyms.map((gym) async {
        final gymId = gym['id'] as String? ?? '';
        try {
          await sendMessageToGym(
            gymId:         gymId,
            gymName:       gym['name'] as String? ?? '',
            ownerUid:      gym['ownerId'] as String? ?? '',
            title:         title,
            body:          body,
            type:          type,
            superAdminUid: superAdminUid,
          );
        } catch (_) {
          failed.add(gymId);
        }
      }),
      eagerError: false,
    );

    if (failed.isNotEmpty) {
      throw Exception(
          'تعذّر إرسال الإشعار إلى ${failed.length} نادٍ: ${failed.join(', ')}');
    }
  }
}

final superAdminServiceProvider = Provider<SuperAdminService>(
  (ref) => SuperAdminService(FirebaseFirestore.instance),
);

final allGymsStreamProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(superAdminServiceProvider).getGymsStream();
});

final superAdminSentMessagesProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  return ref.watch(superAdminServiceProvider).getSentMessagesStream();
});

/// ── Device-change requests ────────────────────────────────────────────────
/// Streams every user who is currently locked out of a new device and waiting
/// for approval (deviceChangeRequested == true). Written by
/// AuthRepository._enforceDeviceBinding when a blocked device tries to sign in.
final deviceChangeRequestsProvider =
    StreamProvider.autoDispose<List<Map<String, dynamic>>>((ref) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('deviceChangeRequested', isEqualTo: true)
      .snapshots()
      .map((snap) => snap.docs.map((d) => {'uid': d.id, ...d.data()}).toList());
});

/// Approves a device change: the pending device becomes the new bound device
/// and the request flags are cleared, so the user can sign in on it.
Future<void> approveDeviceChange(String uid) async {
  final ref = FirebaseFirestore.instance.collection('users').doc(uid);
  final snap = await ref.get();
  final pending = (snap.data()?['pendingDeviceId'] as String?)?.trim() ?? '';
  await ref.set({
    if (pending.isNotEmpty) 'boundDeviceId': pending,
    'pendingDeviceId': FieldValue.delete(),
    'deviceChangeRequested': false,
    'deviceChangeRequestedAt': FieldValue.delete(),
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));
}

/// Rejects a device change: keeps the old bound device, clears the request.
Future<void> rejectDeviceChange(String uid) async {
  await FirebaseFirestore.instance.collection('users').doc(uid).set({
    'pendingDeviceId': FieldValue.delete(),
    'deviceChangeRequested': false,
    'deviceChangeRequestedAt': FieldValue.delete(),
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));
}

/// Fully unbinds the account so the NEXT device to sign in claims it (handy for
/// support when neither the old device nor a pending request is available).
Future<void> resetDeviceBinding(String uid) async {
  await FirebaseFirestore.instance.collection('users').doc(uid).set({
    'boundDeviceId': FieldValue.delete(),
    'pendingDeviceId': FieldValue.delete(),
    'deviceChangeRequested': false,
    'deviceChangeRequestedAt': FieldValue.delete(),
    'updatedAt': FieldValue.serverTimestamp(),
  }, SetOptions(merge: true));
}

/// Coaches for a specific gym (role == 'coach' AND gymId == gymId)
final gymCoachesStreamProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('gymId', isEqualTo: gymId)
      .where('role', isEqualTo: 'coach')
      .snapshots()
      .map((snap) => snap.docs
          .map((d) => {'uid': d.id, ...d.data()})
          .toList());
});

/// Players for a specific gym
final gymPlayersStreamProvider =
    StreamProvider.family<List<Map<String, dynamic>>, String>((ref, gymId) {
  return FirebaseFirestore.instance
      .collection('users')
      .where('gymId', isEqualTo: gymId)
      .where('role', isEqualTo: 'player')
      .snapshots()
      .map((snap) => snap.docs
          .where((d) => d.data()['deleted'] != true) // filter soft-deleted
          .map((d) => {'uid': d.id, ...d.data()})
          .toList());
});
