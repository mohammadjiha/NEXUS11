import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../../smart_workout/data/training_repository.dart';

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
  return ref
      .watch(trainingRepositoryProvider)
      .watchAppData(uid, 'ai_settings')
      .map((d) => (d?['shareForTraining'] as bool?) ?? false);
});

/// Saves the player's choice. Throws when the write fails, so the screen can
/// say so instead of showing a switch that did nothing.
Future<void> setAiTrainingShare(
  TrainingRepository training,
  String uid,
  bool share,
) =>
    training.mergeAppData(uid, 'ai_settings', {
      'shareForTraining': share,
      'updatedAt': FieldValue.serverTimestamp(),
    });
