import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'health_service.dart';

/// Bridges the on-device HealthKit/Health Connect data (only readable on
/// the player's own phone) to Firestore, so a coach can see a player's
/// heart rate + sleep from the player's profile on a different device.
/// There's no background sync — this runs whenever the player opens the
/// wearables screen or taps "sync now", so "last updated" always reflects
/// the last time the player's app was actually open.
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

    if (heartRate == null && samples.isEmpty && sleep == null) {
      return false;
    }

    await doc.set({
      if (heartRate != null) 'heartRateBpm': heartRate,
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
