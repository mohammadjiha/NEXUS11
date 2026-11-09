import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/daily_meal_tracking.dart';

class DailyMealTrackingRepository {
  final _db = FirebaseFirestore.instance;

  DocumentReference _doc(String playerUid, String date) => _db
      .collection('users')
      .doc(playerUid)
      .collection('daily_nutrition')
      .doc(date);

  String _todayStr() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  // ── Player: stream today's tracking ────────────────────────────────────────
  Stream<DailyMealTracking?> todayStream(String playerUid) {
    final date = _todayStr();
    return _doc(playerUid, date).snapshots().map((snap) {
      if (!snap.exists) return null;
      final data = snap.data() as Map<String, dynamic>?;
      if (data == null || !data.containsKey('coachMealTracking')) return null;
      return DailyMealTracking.fromMap(date, data);
    });
  }

  // ── Player: toggle a meal completed/not ────────────────────────────────────
  Future<void> toggleMeal({
    required String playerUid,
    required int mealIdx,
    required List<String> mealNames, // from the coach plan
  }) async {
    final date = _todayStr();
    final ref = _doc(playerUid, date);
    // Read from the local cache first. todayStream already listens to this
    // document, so the cache has it, and the tick flips the moment it is
    // tapped instead of after a server round trip (the write below is
    // applied to the cache straight away too). Only a cache miss — first
    // tap before the stream delivered — goes to the server.
    DocumentSnapshot snap;
    try {
      snap = await ref.get(const GetOptions(source: Source.cache));
    } on FirebaseException {
      snap = await ref.get();
    }

    List<Map<String, dynamic>> meals;

    if (snap.exists) {
      final data = snap.data() as Map<String, dynamic>?;
      final raw = data?['coachMealTracking'] as List?;
      if (raw != null && raw.length == mealNames.length) {
        // Same count: keep each row's completion state but ALWAYS re-sync the
        // meal name from the CURRENT coach plan. Rows used to be reused with
        // their stored names, so a same-count rename by the coach left the
        // player's (and coach's) tracking showing the old names all day.
        meals = List.generate(raw.length, (i) {
          final old = Map<String, dynamic>.from(raw[i] as Map);
          return <String, dynamic>{
            'mealName': mealNames[i],
            'completed': old['completed'] as bool? ?? false,
            'completedAt': old['completedAt'],
          };
        });
      } else {
        // Re-init if lengths differ (plan changed)
        meals = mealNames
            .map((n) => <String, dynamic>{
                  'mealName': n,
                  'completed': false,
                  'completedAt': null,
                })
            .toList();
      }
    } else {
      meals = mealNames
          .map((n) => <String, dynamic>{
                'mealName': n,
                'completed': false,
                'completedAt': null,
              })
          .toList();
    }

    if (mealIdx < meals.length) {
      final current = meals[mealIdx]['completed'] as bool? ?? false;
      meals[mealIdx] = {
        'mealName': meals[mealIdx]['mealName'],
        'completed': !current,
        'completedAt': !current ? Timestamp.now() : null,
      };
    }

    // Batched with a lastActivityLogAt bump on the user doc so
    // firestore.rules' activityLogCooldownPassed() can rate-limit repeated
    // daily_nutrition doc creates (see firestore.rules daily_nutrition
    // create rule). Harmless to include on every toggle, not just the first
    // one of the day — it's a no-op for the "update" path (existing doc) and
    // only matters the moment a brand-new date doc gets created.
    final batch = _db.batch();
    batch.set(
      ref,
      {
        'coachMealTracking': meals,
        'trackingUpdatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
    batch.set(
      _db.collection('users').doc(playerUid),
      {'lastActivityLogAt': FieldValue.serverTimestamp()},
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  // ── Coach: last 7 days for a player ────────────────────────────────────────
  Future<List<DailyMealTracking>> getLast7Days(String playerUid) async {
    final now = DateTime.now();
    final futures = <Future<DailyMealTracking>>[];

    for (int i = 0; i < 7; i++) {
      final d = now.subtract(Duration(days: i));
      final dateStr =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

      futures.add(_doc(playerUid, dateStr).get().then((snap) {
        if (!snap.exists) return DailyMealTracking.empty(dateStr);
        final data = snap.data() as Map<String, dynamic>?;
        if (data == null || !data.containsKey('coachMealTracking')) {
          return DailyMealTracking.empty(dateStr);
        }
        return DailyMealTracking.fromMap(dateStr, data);
      }));
    }

    return Future.wait(futures);
  }

  // ── Coach: LIVE last-7-days stream ─────────────────────────────────────────
  // A single realtime query so the coach sees the player's meal-plan progress
  // update the instant the player ticks a meal — the old one-time FutureProvider
  // cached an early (often empty) result and never refreshed, so the coach
  // "couldn't see" anything the player logged after opening the screen.
  Stream<List<DailyMealTracking>> last7DaysStream(String playerUid) {
    final now = DateTime.now();
    final dates = List.generate(7, (i) {
      final d = now.subtract(Duration(days: i));
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    });
    return _db
        .collection('users')
        .doc(playerUid)
        .collection('daily_nutrition')
        .where(FieldPath.documentId, whereIn: dates)
        .snapshots()
        .map((snap) {
      final byDate = {for (final doc in snap.docs) doc.id: doc.data()};
      return dates.map((dateStr) {
        final data = byDate[dateStr];
        if (data == null || !data.containsKey('coachMealTracking')) {
          return DailyMealTracking.empty(dateStr);
        }
        return DailyMealTracking.fromMap(dateStr, data);
      }).toList();
    });
  }

  /// Merges [fields] into [playerUid]'s nutrition day [date] (yyyy-MM-dd).
  Future<void> mergeDay(
          String playerUid, String date, Map<String, dynamic> fields) =>
      _doc(playerUid, date).set(fields, SetOptions(merge: true));
}

final dailyMealTrackingRepositoryProvider =
    Provider<DailyMealTrackingRepository>((_) => DailyMealTrackingRepository());

// ── Riverpod providers ────────────────────────────────────────────────────────

final todayMealTrackingProvider =
    StreamProvider.family<DailyMealTracking?, String>((ref, playerUid) {
  return ref
      .read(dailyMealTrackingRepositoryProvider)
      .todayStream(playerUid);
});

// LIVE (was a one-time FutureProvider that cached a stale/empty result, which
// is why the coach couldn't see the player's meal-plan progress). autoDispose
// so it re-subscribes fresh each time the coach opens the nutrition screen.
final last7DaysTrackingProvider =
    StreamProvider.autoDispose.family<List<DailyMealTracking>, String>(
        (ref, playerUid) {
  return ref
      .read(dailyMealTrackingRepositoryProvider)
      .last7DaysStream(playerUid);
});
