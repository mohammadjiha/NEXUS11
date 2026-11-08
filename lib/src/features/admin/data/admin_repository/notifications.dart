part of '../admin_repository.dart';

mixin _Notifications on _AdminRepositoryBase {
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
    final res = await callable.call<dynamic>(<String, dynamic>{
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
    } catch (caught) {
      logIgnoredError(caught, 'admin.notifications');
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
}
