import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:nexus/core/localization/app_localizations.dart';

import '../utils/actor_stamp.dart';
import '../utils/subscription_dates.dart';

/// Freezing and unfreezing a player's subscription — the one implementation
/// the gym admin and the super admin both use, so a freeze means the same
/// thing whoever presses the button.
///
/// * Freeze: the end date moves out by the freeze's days straight away, and
///   the player is locked out while it runs. It lifts by itself when the
///   days are up (the app and the security rules both read frozenAt +
///   freezeDays; a daily server job then clears the flag).
/// * Unfreeze early: the days that were NOT used come back off the end
///   date, so stopping a 30-day freeze after 10 days adds 10 days, not 30.
///
/// Both run in a transaction against the user document (and the gym's
/// member mirror when one exists), so the end date is always worked out from
/// what is stored now, not from what a screen loaded a minute ago.
class SubscriptionFreezeService {
  SubscriptionFreezeService._();

  static DocumentReference<Map<String, dynamic>>? _mirrorRef(
    FirebaseFirestore db,
    String? gymId,
    String uid,
  ) =>
      gymId == null || gymId.isEmpty
          ? null
          : db.collection('gyms').doc(gymId).collection('members').doc(uid);

  /// Freezes for [days] days. Throws a [StateError] with an Arabic message
  /// when the subscription has already ended (renew it instead) or is
  /// already frozen.
  static Future<void> freeze({
    required String uid,
    required String? gymId,
    required int days,
    required String reason,
    FirebaseFirestore? firestore,
  }) async {
    if (days <= 0) throw StateError(L.t('Freeze days must be more than zero', 'عدد أيام التجميد لازم يكون أكثر من صفر'));
    final db = firestore ?? FirebaseFirestore.instance;
    final userRef = db.collection('users').doc(uid);
    final mirrorRef = _mirrorRef(db, gymId, uid);
    await db.runTransaction((tx) async {
      final snap = await tx.get(userRef);
      final mirror = mirrorRef == null ? null : await tx.get(mirrorRef);
      final data = snap.data() ?? const <String, dynamic>{};
      final end = parseSubscriptionDate(data['subscriptionEnd']);
      if (end == null || isSubscriptionOver(end)) {
        throw StateError(
            L.t('The subscription has ended — renew it first. A freeze only pauses an active subscription', 'الاشتراك منتهي — جدّده أول، التجميد بيوقف العدّ لاشتراك شغّال بس'));
      }
      if (isFreezeActive(
        isFrozen: data['isFrozen'] == true,
        frozenAt: parseSubscriptionDate(data['frozenAt']),
        freezeDays: (data['freezeDays'] as num?)?.toInt() ?? 0,
      )) {
        throw StateError(L.t('The subscription is already frozen', 'الاشتراك مجمّد أصلاً'));
      }
      final newEnd = subscriptionEndTimestamp(
        effectiveSubscriptionEnd(end).add(Duration(days: days)),
      );
      final fields = <String, dynamic>{
        'isFrozen': true,
        'frozenAt': FieldValue.serverTimestamp(),
        'freezeDays': days,
        'freezeReason': reason.trim(),
        'subscriptionEnd': newEnd,
        'updatedAt': FieldValue.serverTimestamp(),
        ...actorStamp(),
      };
      tx.update(userRef, fields);
      if (mirrorRef != null && mirror != null && mirror.exists) {
        tx.update(mirrorRef, fields);
      }
    });
  }

  /// Lifts the freeze now. Days of it not used come back off the end date.
  static Future<void> unfreeze({
    required String uid,
    required String? gymId,
    FirebaseFirestore? firestore,
  }) async {
    final db = firestore ?? FirebaseFirestore.instance;
    final userRef = db.collection('users').doc(uid);
    final mirrorRef = _mirrorRef(db, gymId, uid);
    await db.runTransaction((tx) async {
      final snap = await tx.get(userRef);
      final mirror = mirrorRef == null ? null : await tx.get(mirrorRef);
      final data = snap.data() ?? const <String, dynamic>{};
      final end = parseSubscriptionDate(data['subscriptionEnd']);
      final unused = unusedFreezeDays(
        parseSubscriptionDate(data['frozenAt']),
        (data['freezeDays'] as num?)?.toInt() ?? 0,
      );
      final fields = <String, dynamic>{
        'isFrozen': false,
        'frozenAt': FieldValue.delete(),
        'freezeDays': FieldValue.delete(),
        'freezeReason': FieldValue.delete(),
        if (end != null && unused > 0)
          'subscriptionEnd': subscriptionEndTimestamp(
            effectiveSubscriptionEnd(end).subtract(Duration(days: unused)),
          ),
        'updatedAt': FieldValue.serverTimestamp(),
        ...actorStamp(),
      };
      tx.update(userRef, fields);
      if (mirrorRef != null && mirror != null && mirror.exists) {
        tx.update(mirrorRef, fields);
      }
    });
  }
}
