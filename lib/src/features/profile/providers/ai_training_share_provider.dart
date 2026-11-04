import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';

/// Whether the player lets NEXUS keep the AI's answers to them (workout and
/// meal plans, AI tracking, coach chat) to train NEXUS's own model.
///
/// Off until the player turns it on. The server reads the same doc
/// (functions/training_log.js) and keeps nothing without it; what it keeps
/// has the player's, buddy's and coach's names swapped out and a one-way key
/// in place of their account id.
final aiTrainingShareProvider = StreamProvider<bool>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.value?.uid));
  if (uid == null) return Stream.value(false);
  return aiSettingsDoc(
    uid,
  ).snapshots().map((s) => (s.data()?['shareForTraining'] as bool?) ?? false);
});

DocumentReference<Map<String, dynamic>> aiSettingsDoc(String uid) =>
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('appData')
        .doc('ai_settings');

/// Saves the player's choice. Throws when the write fails, so the screen can
/// say so instead of showing a switch that did nothing.
Future<void> setAiTrainingShare(String uid, bool share) =>
    aiSettingsDoc(uid).set({
      'shareForTraining': share,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
