import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../../auth/data/auth_repository.dart';
import '../domain/models/diet_template_model.dart';

/// Today's water intake, in millilitres.
///
/// Stored as a single `waterMl` field on the day's existing
/// users/{uid}/daily_nutrition/{yyyy-MM-dd} document — the same document
/// daily_meal_plan_screen already writes macros into. Reusing it means:
///
///   * firestore.rules needs no change (the collection is already scoped to the
///     owner, with a date-shaped id and an anti-farming cooldown on create);
///   * a coach reading the player's nutrition day sees water beside the macros
///     instead of having to look somewhere else;
///   * no extra document read per day.
class WaterRepository {
  WaterRepository(this._uid);

  final String _uid;

  static String todayId([DateTime? now]) {
    final d = now ?? DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  DocumentReference<Map<String, dynamic>> _doc(String date) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('daily_nutrition')
          .doc(date);

  Stream<int> todayStream() {
    return _doc(todayId()).snapshots().map((snap) {
      if (!snap.exists) return 0;
      return (snap.data()?['waterMl'] as num?)?.round() ?? 0;
    });
  }

  /// Adds [ml] to today's total. Pass a negative value to undo.
  ///
  /// FieldValue.increment rather than read-then-write: two taps in flight at
  /// once would otherwise race and one of them would be lost. It also applies
  /// to the local cache immediately, so the number moves the instant the button
  /// is pressed instead of after a server round-trip.
  Future<void> add(int ml) async {
    await _doc(todayId()).set({
      'date': todayId(),
      'waterMl': FieldValue.increment(ml),
      'syncedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Clamps a would-be negative total back to zero.
  ///
  /// increment(-250) on a total of 100 would leave -150, and a negative intake
  /// is meaningless. Called after an undo.
  Future<void> clampToZero() async {
    final snap = await _doc(todayId()).get();
    final current = (snap.data()?['waterMl'] as num?)?.round() ?? 0;
    if (current < 0) {
      await _doc(todayId()).set({'waterMl': 0}, SetOptions(merge: true));
    }
  }
}

final waterRepositoryProvider = Provider<WaterRepository?>((ref) {
  final uid = ref.watch(authStateProvider).asData?.value?.uid;
  if (uid == null || uid.isEmpty) return null;
  return WaterRepository(uid);
});

/// Millilitres drunk today.
final waterTodayProvider = StreamProvider<int>((ref) {
  final repo = ref.watch(waterRepositoryProvider);
  if (repo == null) return Stream.value(0);
  return repo.todayStream();
});

/// The day's water target in millilitres, taken from the active diet plan.
///
/// This is a real number the plan already carries (DietTemplateModel.
/// waterLiters), not a hardcoded 2000 — a cutting plan and a bulking plan
/// prescribe different amounts. Falls back to 2000 ml only when the player has
/// no plan at all, which is the usual general-population guideline.
final waterGoalProvider = Provider<int>((ref) {
  const fallbackMl = 2000;

  final raw = ref
      .watch(sharedPreferencesProvider)
      .getString('nutrition_active_template_json');
  if (raw == null || raw.isEmpty) return fallbackMl;

  try {
    final template = DietTemplateModel.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
    final ml = (template.waterLiters * 1000).round();
    return ml > 0 ? ml : fallbackMl;
  } catch (_) {
    return fallbackMl;
  }
});
