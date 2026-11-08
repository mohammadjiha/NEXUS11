import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../../user/data/user_repository.dart';

class NotificationModel {
  final String id;
  final String title;
  final String body;
  final bool read;
  final DateTime createdAt;

  /// Where tapping it leads (e.g. `/spot_chat?id=…`), or empty.
  final String route;

  /// What kind of notification (e.g. `spot_request`), or empty.
  final String type;

  NotificationModel({
    required this.id,
    required this.title,
    required this.body,
    required this.read,
    required this.createdAt,
    this.route = '',
    this.type = '',
  });

  factory NotificationModel.fromMap(String id, Map<String, dynamic> map) {
    return NotificationModel(
      id: id,
      title: map['title'] as String? ?? '',
      body: map['body'] as String? ?? '',
      read: map['read'] as bool? ?? false,
      createdAt: _parseSafeDate(map['createdAt']) ?? DateTime.now(),
      route: map['route'] is String ? map['route'] as String : '',
      type: map['type'] is String ? map['type'] as String : '',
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

// authStateProvider is declared canonically in auth_repository.dart — use that import.

final notificationsProvider =
    StreamProvider.autoDispose<List<NotificationModel>>((ref) {
      final user = ref.watch(authStateProvider).value;
      if (user == null) return Stream.value([]);

      // Capped at 50 — prevents unbounded reads as history grows.
      return ref.watch(userRepositoryProvider).watchNotifications(user.uid).map(
            (docs) => [
              for (final d in docs) NotificationModel.fromMap(d.id, d.data),
            ],
          );
    });

final unreadNotificationsCountProvider = Provider.autoDispose<int>((ref) {
  final notifications = ref.watch(notificationsProvider).asData?.value ?? [];
  return notifications.where((n) => !n.read).length;
});

final markNotificationReadProvider = Provider.autoDispose(
  (ref) => (String notificationId) async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    await ref.read(userRepositoryProvider).markNotificationRead(uid, notificationId);
  },
);

final deleteNotificationProvider = Provider.autoDispose(
  (ref) => (String notificationId) async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    await ref.read(userRepositoryProvider).deleteNotification(uid, notificationId);
  },
);

/// Deletes ALL of the current user's notifications (batched, 400 at a time) so
/// they can clear the whole list at once instead of one-by-one — keeps stored
/// notification history from piling up. Works for player, coach and admin
/// since each deletes only their own subcollection.
final clearAllNotificationsProvider = Provider.autoDispose(
  (ref) => () async {
    final uid = ref.read(authRepositoryProvider).currentUser?.uid;
    if (uid == null) return;
    await ref.read(userRepositoryProvider).clearNotifications(uid);
  },
);
