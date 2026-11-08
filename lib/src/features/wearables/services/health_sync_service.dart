import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:nexus/src/core/utils/report_error.dart';

import '../steps/step_state.dart';
import '../steps/step_store.dart';
import '../steps/step_tracker.dart';
import 'health_service.dart';

/// Bridges the on-device HealthKit/Health Connect data (only readable on
/// the player's own phone) to Firestore, so a coach can see a player's
/// heart rate + sleep from the player's profile on a different device.
/// There's no background sync — this runs whenever the player opens the
/// wearables screen or taps "sync now", and (once a watch is linked) each
/// time the app comes to the foreground, at most every 15 minutes — so
/// "last updated" always reflects the last time the player's app was open.
class HealthSyncService {
  static final _db = FirebaseFirestore.instance;

  static String get _currentUid => FirebaseAuth.instance.currentUser?.uid ?? '';

  static DocumentReference<Map<String, dynamic>>? _docFor(String uid) {
    if (uid.isEmpty) return null;
    return _db.collection('users').doc(uid).collection('healthMetrics').doc('current');
  }

  /// Reads real data off the device via [HealthService] and pushes a
  /// snapshot to Firestore. Returns true if it found and wrote anything.
  static Future<bool> syncNow() async {
    final uid = _currentUid;
    final doc = _docFor(uid);
    if (doc == null) return false;

    final heartRate = await healthService.getLatestHeartRate();
    final samples = await healthService.getHeartRateSamples();
    final sleep = await healthService.getLastNightSleep();
    final kcal = await healthService.getTodayActiveEnergy();

    // Steps: the same figure the player sees (the step counter, lifted by
    // Health when a watch counted more).
    final now = DateTime.now();
    final day = stepDayKey(now);
    var steps = await healthService.getTodaySteps();
    final counted = await StepTracker.instance.todayNow();
    if (counted > steps) steps = counted;
    final goal = (await StepStore.loadConfig()).goal;

    if (heartRate == null &&
        samples.isEmpty &&
        sleep == null &&
        steps <= 0 &&
        kcal <= 0) {
      return false;
    }

    await doc.set({
      // Steps and calories are TODAY's running totals, so they carry the
      // day they belong to — a coach looking tomorrow morning must not read
      // yesterday's count as today's.
      'activityDay': day,
      'stepsToday': steps,
      'activeKcalToday': kcal,
      'stepGoal': goal,
      'heartRateBpm': ?heartRate,
      'heartRateSamples': samples
          .map((s) => {'t': Timestamp.fromDate(s.time), 'v': s.bpm})
          .toList(),
      if (sleep != null) ...{
        'sleepMinutes': sleep.totalAsleep.inMinutes,
        'sleepDeepMinutes': sleep.deep.inMinutes,
        'sleepRemMinutes': sleep.rem.inMinutes,
        'sleepLightMinutes': sleep.light.inMinutes,
        'sleepAwakeMinutes': sleep.awake.inMinutes,
        'sleepQuality': sleep.quality,
        'bedtime': sleep.bedtime != null ? Timestamp.fromDate(sleep.bedtime!) : null,
        'wakeTime': sleep.wakeTime != null ? Timestamp.fromDate(sleep.wakeTime!) : null,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return true;
  }

  static DateTime? _lastAutoSync;

  /// The automatic sync: only for a player who has linked a watch, and at
  /// most once every [every]. Returns true when it actually ran (whether or
  /// not it found anything), so the caller knows to refresh its readers.
  static Future<bool> syncIfDue({
    Duration every = const Duration(minutes: 15),
  }) async {
    final now = DateTime.now();
    final last = _lastAutoSync;
    if (last != null && now.difference(last) < every) return false;
    _lastAutoSync = now;
    if (!await healthService.wasLinked()) return false;
    try {
      await syncNow();
    } catch (caught) {
      logIgnoredError(caught, 'wearables.health_sync_service');
      // Offline, or a rule refused the write — the readers are still worth
      // refreshing locally.
    }
    return true;
  }

  /// The current player's own synced snapshot.
  static Stream<Map<String, dynamic>?> myMetricsStream() {
    final doc = _docFor(_currentUid);
    if (doc == null) return Stream.value(null);
    return doc.snapshots().map((s) => s.data());
  }

  /// A specific player's synced snapshot — for the coach's player-profile
  /// view. Firestore rules restrict this to the player's own coach/admin
  /// or Super Admin.
  static Stream<Map<String, dynamic>?> metricsStreamFor(String uid) {
    final doc = _docFor(uid);
    if (doc == null) return Stream.value(null);
    return doc.snapshots().map((s) => s.data());
  }
}
