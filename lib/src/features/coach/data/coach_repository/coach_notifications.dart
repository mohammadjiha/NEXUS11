part of '../coach_repository.dart';

/// Alerts and notifications a coach sends to players.
extension CoachRepositoryNotifications on CoachRepository {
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
    if (currentUser == null) throw StateError('Not signed in');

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
