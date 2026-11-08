import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../../../core/data/actor_stamp.dart';
import '../../../core/services/subscription_freeze_service.dart';

/// Every write the in-app Super Admin makes on a person or a gym.
///
/// All of them are allowed by firestore.rules only for a super admin (the
/// `allow read, write: if isSuperAdmin()` lines) — nothing here widens what
/// any other role can do. Where a gym keeps a mirror of a member under
/// gyms/{gymId}/members/{uid}, the mirror is updated too, but only if it
/// exists: coaches and owners do not always have one, and creating a stray
/// member row would put them in the gym's player lists.
class SaActions {
  SaActions._();

  static final _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _db.collection('users').doc(uid);

  static Future<void> _mirror(
      String? gymId, String uid, Map<String, dynamic> fields) async {
    if (gymId == null || gymId.isEmpty) return;
    final ref = _db.collection('gyms').doc(gymId).collection('members').doc(uid);
    final snap = await ref.get();
    if (snap.exists) await ref.set(fields, SetOptions(merge: true));
  }

  static Future<void> update(String uid, Map<String, dynamic> fields,
      {String? gymId, Map<String, dynamic>? mirror}) async {
    await _user(uid).set({
      ...fields,
      'updatedAt': FieldValue.serverTimestamp(),
      ...actorStamp(),
    }, SetOptions(merge: true));
    if (mirror != null) await _mirror(gymId, uid, mirror);
  }

  static Future<void> setActive(String uid, String? gymId, bool active) =>
      update(uid, {'isActive': active},
          gymId: gymId,
          mirror: {'status': active ? 'active' : 'suspended'});

  /// The same freeze the gym admin uses (SubscriptionFreezeService): the
  /// end moves out by [days], read from the stored document; an ended
  /// subscription can't be frozen. [currentEnd] is no longer used.
  static Future<void> freeze(String uid, String? gymId,
          {required int days, required String reason, DateTime? currentEnd}) =>
      SubscriptionFreezeService.freeze(
          uid: uid, gymId: gymId, days: days, reason: reason);

  /// Lifts the freeze; days of it not used come back off the end date.
  static Future<void> unfreeze(String uid, String? gymId) =>
      SubscriptionFreezeService.unfreeze(uid: uid, gymId: gymId);

  /// PRO features and the ad switch. Turning a PRO feature on also marks any
  /// pending request for it approved.
  static Future<void> setFlag(String uid, String field, bool value) async {
    await update(uid, {field: value});
    if (value &&
        (field == 'proFoodScan' ||
            field == 'proFormCheck' ||
            field == 'proAiCoachPlan')) {
      final req = _db.collection('proRequests').doc('${uid}_$field');
      final s = await req.get();
      if (s.exists) {
        await req.set({
          'status': 'approved',
          'decidedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    }
  }

  static Future<void> setRole(String uid, String? gymId, String role) =>
      update(uid, {'role': role}, gymId: gymId, mirror: {'role': role});

  static Future<void> assignCoach(String uid, String? gymId,
      {required String coachUid, required String coachName}) {
    final f = {
      'assignedCoachUid': coachUid.isEmpty ? FieldValue.delete() : coachUid,
      'assignedCoachName': coachName.isEmpty ? FieldValue.delete() : coachName,
    };
    return update(uid, f, gymId: gymId, mirror: f);
  }

  static Future<void> editProfile(String uid, String? gymId,
      {required String firstName, required String lastName, required String phone}) {
    final f = {
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'phone': phone.trim(),
    };
    return update(uid, f, gymId: gymId, mirror: f);
  }

  /// A new temporary password; the person picks their own at next login.
  /// Returns (password, the email they sign in with).
  static Future<(String, String)> resetPassword(String uid) async {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    final pw = List.generate(10, (_) => chars[r.nextInt(chars.length)]).join();
    final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable('updatePlayerPassword')
        .call<dynamic>({'targetUid': uid, 'newPassword': pw, 'temporary': true});
    final email = (res.data as Map?)?['authEmail'] as String? ?? '';
    return (pw, email);
  }

  /// Soft delete through the same Cloud Function the gym admin uses: the
  /// sign-in, email and phone are released; the record stays marked deleted.
  /// Any account — player, coach, owner or kitchen, with or without a gym.
  /// superAdminDeleteUser removes sign-in (email and phone freed), cleans the
  /// gym lists and, for a kitchen, its storefront; the profile is kept as a
  /// tombstone so payments and orders still resolve.
  static Future<void> deleteAccount(String uid) {
    return FirebaseFunctions.instanceFor(region: 'us-central1')
        .httpsCallable(
          'superAdminDeleteUser',
          options: HttpsCallableOptions(timeout: const Duration(seconds: 120)),
        )
        .call<dynamic>(<String, dynamic>{'uid': uid});
  }

  /// A notification straight to one person (push via onNotificationCreated).
  ///
  /// Returns the notification's document: onNotificationCreated writes
  /// `push.status` on it once it knows whether the phone was reached — see
  /// [pushOutcome].
  static Future<DocumentReference<Map<String, dynamic>>> notify(
      String uid, String title, String body,
      {required String senderUid}) {
    return _user(uid).collection('notifications').add({
      'title': title.trim(),
      'body': body.trim(),
      'type': 'super_admin',
      'read': false,
      'senderId': senderUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// What became of the push for [notif]: the `push.status` the server
  /// writes ('sent', 'no_token', 'token_dead', 'apns_key', 'failed'), or
  /// null if it has not said within [wait] — the function not deployed, or
  /// still cold-starting.
  static Future<String?> pushOutcome(
    DocumentReference<Map<String, dynamic>> notif, {
    Duration wait = const Duration(seconds: 20),
  }) async {
    try {
      final snap = await notif
          .snapshots()
          .firstWhere((s) => s.data()?['push'] is Map)
          .timeout(wait);
      return (snap.data()!['push'] as Map)['status'] as String?;
    } catch (caught) {
      logIgnoredError(caught, 'super_admin.sa_actions');
      return null;
    }
  }

  // ── Gyms ──────────────────────────────────────────────────────────────────

  static Future<void> updateGym(String gymId, Map<String, dynamic> fields) =>
      _db.collection('gyms').doc(gymId).set({
        ...fields,
        'updatedAt': FieldValue.serverTimestamp(),
        ...actorStamp(),
      }, SetOptions(merge: true));
}
