import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:nexus/src/core/utils/report_error.dart';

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

  /// Reports why Firestore is refusing, in the rule's own terms.
  ///
  /// accountUsable() in firestore.rules decides on exactly three fields of
  /// users/{uid} — isActive, isFrozen and subscriptionEnd — and that document
  /// IS readable by its owner. So rather than guessing which condition failed,
  /// this reads the same three values the rule reads and reports them.
  ///
  /// If all three look fine and the write is still denied, the rules running in
  /// the project are older than firebase/firestore.rules in this repo.
  Future<String> diagnose() async {
    final lines = <String>[];

    // Two subcollections of the SAME user document, both gated by the SAME
    // accountUsable() check in the SAME rules file. If one is readable and the
    // other is not, the account is fine and the rules running in the project
    // are missing a block that firebase/firestore.rules has — i.e. what is
    // deployed is older than what is committed.
    try {
      await _doc(todayId()).get();
      lines.add('read daily_nutrition: OK');
    } on FirebaseException catch (e) {
      lines.add('read daily_nutrition: ${e.code}');
    }

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .collection('metrics')
          .doc('body_composition')
          .get();
      lines.add('read metrics:         OK');
    } on FirebaseException catch (e) {
      lines.add('read metrics:         ${e.code}');
    }

    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(_uid)
          .get();
      lines.add('read users doc:       OK');
      if (!snap.exists) {
        lines.add('users/$_uid: MISSING');
        // accountUsable() does get(...).data on this document. If it is not
        // there the rule errors, and an erroring rule denies.
        lines.add('→ accountUsable() cannot evaluate');
      } else {
        final d = snap.data() ?? {};
        final end = d['subscriptionEnd'];
        lines
          ..add('isActive: ${d['isActive']}')
          ..add('isFrozen: ${d['isFrozen']}')
          ..add(
            'subscriptionEnd: ${end is Timestamp ? end.toDate().toIso8601String() : end}',
          )
          ..add('lastActivityLogAt: ${d['lastActivityLogAt']}');
      }
    } on FirebaseException catch (e) {
      lines.add('read users/$_uid: ${e.code}');
    }

    lines.add('uid: $_uid');
    lines.add('doc: ${todayId()}');

    final nutritionOk = lines.contains('read daily_nutrition: OK');
    final metricsOk = lines.contains('read metrics:         OK');
    final userDocOk = lines.contains('read users doc:       OK');

    lines.add('');
    if (userDocOk && !nutritionOk && !metricsOk) {
      // The earlier version of this verdict blamed App Check here. That was
      // wrong: App Check and a bad project id deny EVERYTHING, including the
      // parent document — and the parent reads fine. A ruleset that grants the
      // parent and no subcollection is simply a ruleset missing those matches,
      // because Firestore rules never cascade into subcollections.
      lines.add('VERDICT: users/{uid} reads, but NO');
      lines.add('subcollection does. Rules do not cascade,');
      lines.add('so the deployed ruleset has no matches for');
      lines.add('them — it is older than');
      lines.add('firebase/firestore.rules. Deploy it.');
    } else if (!userDocOk) {
      lines.add('VERDICT: even users/{uid} is denied —');
      lines.add('check App Check and the project id first.');
    } else if (!nutritionOk) {
      lines.add('VERDICT: metrics reads, daily_nutrition');
      lines.add('does not — only that block is stale.');
    } else {
      lines.add('VERDICT: reads fine; the write itself was');
      lines.add('refused — likely the create cooldown.');
    }

    final report = lines.join('\n');
    debugPrint('[Water] diagnosis\n$report');
    return report;
  }

  /// Adds [ml] to today's total. Pass a negative value to undo.
  ///
  /// FieldValue.increment rather than read-then-write: two taps in flight at
  /// once would otherwise race and one of them would be lost. It also applies
  /// to the local cache immediately, so the number moves the instant the button
  /// is pressed instead of after a server round-trip.
  ///
  /// Returns null on success, or a short reason on failure. It does NOT throw:
  /// the first version of this method had no error handling at all, so a rules
  /// rejection vanished into an unhandled async error and the counter simply
  /// sat at zero with nothing on screen to explain why. A write the user
  /// triggered has to report back to the user.
  Future<String?> add(int ml) async {
    try {
      // Batched with a lastActivityLogAt bump on the user doc, matching every
      // other daily_nutrition writer in the app (daily_meal_tracking_repository,
      // exercise_history_provider, ai_coach_plan_provider). firestore.rules'
      // activityLogCooldownPassed() rate-limits CREATES of these date docs, and
      // this repository was the only writer not participating in that scheme —
      // an inconsistency on my part, not a deliberate exemption.
      //
      // Harmless on the update path (the doc already exists); it only matters
      // the moment a brand-new date doc is created.
      final db = FirebaseFirestore.instance;
      final batch = db.batch();
      batch.set(_doc(todayId()), {
        'date': todayId(),
        'waterMl': FieldValue.increment(ml),
        'syncedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      batch.set(db.collection('users').doc(_uid), {
        'lastActivityLogAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await batch.commit();
      return null;
    } on FirebaseException catch (e) {
      debugPrint('[Water] ${e.plugin}/${e.code}: ${e.message}');
      return e.code;
    } catch (e) {
      debugPrint('[Water] $e');
      return e.toString();
    }
  }

  /// Clamps a would-be negative total back to zero.
  ///
  /// increment(-250) on a total of 100 would leave -150, and a negative intake
  /// is meaningless. Called after an undo.
  Future<void> clampToZero() async {
    try {
      final snap = await _doc(todayId()).get();
      final current = (snap.data()?['waterMl'] as num?)?.round() ?? 0;
      if (current < 0) {
        await _doc(todayId()).set({'waterMl': 0}, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('[Water] clamp failed: $e');
    }
  }
}

final waterRepositoryProvider = Provider<WaterRepository?>((ref) {
  final uid = ref.watch(authStateProvider.select((u) => u.asData?.value?.uid));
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
  } catch (caught) {
    logIgnoredError(caught, 'nutrition.water_repository');
    return fallbackMl;
  }
});
