import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../presentation/widgets/trophy_animation_dialog.dart';

final trophyServiceProvider = Provider<TrophyService>((ref) => TrophyService());

class TrophyService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Future<void> awardTrophies({
    required BuildContext context,
    required String uid,
    required int amount,
    required String reason,
  }) async {
    try {
      // 1. Update Firestore
      // lastTrophyAwardAt must be bumped in the same write — see
      // firestore.rules trophyFieldsValid()/trophyCooldownPassed(), which
      // caps how much/how often a player can move their own trophies/cups
      // (closes a direct leaderboard-manipulation vector: without this,
      // hasOnly() only restricted which fields could change, not the value,
      // so a player could set trophies to any number in one write).
      await _firestore.collection('users').doc(uid).update({
        'trophies': FieldValue.increment(amount),
        'cups': FieldValue.increment(amount),
        'lastTrophyAwardAt': FieldValue.serverTimestamp(),
      });

      // 2. Show Animation Overlay
      if (context.mounted) {
        TrophyAnimationOverlay.show(context, amount, reason);
      }
    } catch (e) {
      debugPrint('Error awarding trophies: $e');
    }
  }

  Future<bool> awardTrophiesOnce({
    required BuildContext context,
    required String uid,
    required String awardId,
    required int amount,
    required String reason,
  }) async {
    try {
      final safeAwardId = awardId.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
      final userRef = _firestore.collection('users').doc(uid);
      final awardRef = userRef.collection('trophyAwards').doc(safeAwardId);

      final wasAwarded = await _firestore.runTransaction<bool>((
        transaction,
      ) async {
        final awardSnapshot = await transaction.get(awardRef);
        if (awardSnapshot.exists) return false;

        transaction.set(awardRef, {
          'id': safeAwardId,
          'amount': amount,
          'reason': reason,
          'createdAt': FieldValue.serverTimestamp(),
        });
        // See firestore.rules trophyFieldsValid() — lastTrophyAwardAt must be
        // bumped alongside any trophies/cups change or the whole write is
        // rejected.
        transaction.update(userRef, {
          'trophies': FieldValue.increment(amount),
          'cups': FieldValue.increment(amount),
          'lastTrophyAwardAt': FieldValue.serverTimestamp(),
        });
        return true;
      });

      if (wasAwarded && context.mounted) {
        TrophyAnimationOverlay.show(context, amount, reason);
      }

      return wasAwarded;
    } catch (e) {
      debugPrint('Error awarding trophies once: $e');
      return false;
    }
  }
}
