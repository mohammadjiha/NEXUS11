import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../presentation/widgets/trophy_animation_dialog.dart';

final trophyServiceProvider = Provider<TrophyService>((ref) => TrophyService());

/// Shows the trophy animation when the SERVER awards trophies.
///
/// The app no longer writes trophies itself. It used to (awardTrophiesOnce),
/// which let a player farm them: tick a few sets, tap Finish, repeat — up to
/// 35 a time with no daily limit. Now the Cloud Functions decide
/// (onWorkoutSessionCreated / onNutritionDayFinished, see TROPHY in
/// functions/trophies.js) and write a receipt to users/{uid}/trophyAwards/{id}.
/// This waits for that receipt and plays the animation with the real amount —
/// or plays nothing when the server decided it didn't count (a second workout
/// the same day, a 5-minute session).
class TrophyService {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Award ids, matching the server: one per workout session, one per
  /// nutrition day.
  static String workoutAwardId(String sessionId) => 'w_$sessionId';
  static String nutritionAwardId(String dateKey) => 'n_$dateKey';

  /// Waits up to [timeout] for the award [awardId], then shows it if it paid
  /// anything. Fire-and-forget; never throws.
  Future<void> showWhenAwarded({
    required BuildContext context,
    required String uid,
    required String awardId,
    required String reason,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final ref = _firestore
        .collection('users')
        .doc(uid)
        .collection('trophyAwards')
        .doc(awardId);
    StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? sub;
    final done = Completer<int?>();
    final timer = Timer(timeout, () {
      if (!done.isCompleted) done.complete(null);
    });
    try {
      sub = ref.snapshots().listen(
        (snap) {
          if (!snap.exists || done.isCompleted) return;
          final amount = (snap.data()?['amount'] as num?)?.toInt() ?? 0;
          done.complete(amount);
        },
        onError: (Object _) {
          if (!done.isCompleted) done.complete(null);
        },
      );
      final amount = await done.future;
      if (amount != null && amount > 0 && context.mounted) {
        TrophyAnimationOverlay.show(context, amount, reason);
      }
    } catch (e) {
      debugPrint('TrophyService: $e');
    } finally {
      timer.cancel();
      await sub?.cancel();
    }
  }
}
