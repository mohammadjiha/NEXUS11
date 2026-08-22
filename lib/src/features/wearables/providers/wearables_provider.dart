import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../services/health_service.dart';
import '../services/health_sync_service.dart';

/// Whether the player has granted Apple Health / Health Connect permissions
/// this session. Not persisted — re-checked each app launch by attempting
/// requestPermissions() again (the OS remembers the actual grant either way).
final connectedWearableProvider = StateProvider<bool>((ref) => false);

final heartRateProvider = FutureProvider<int?>((ref) async {
  return healthService.getLatestHeartRate();
});

final stepsProvider = FutureProvider<int>((ref) async {
  return healthService.getTodaySteps();
});

/// Calories actively burned today, per the connected watch. 0 when no device
/// is connected — which the UI must present as "not tracked", not as "you
/// burned nothing".
final activeEnergyProvider = FutureProvider<int>((ref) async {
  return healthService.getTodayActiveEnergy();
});

final heartRateSamplesProvider = FutureProvider<List<HeartRateSample>>((ref) async {
  return healthService.getHeartRateSamples();
});

final sleepSummaryProvider = FutureProvider<SleepSummary?>((ref) async {
  return healthService.getLastNightSleep();
});

/// The current player's own last-synced health snapshot from Firestore —
/// what a coach would also see on the player's profile.
final myHealthMetricsStreamProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  return HealthSyncService.myMetricsStream();
});

/// A specific player's synced health snapshot — used on the coach's
/// player-profile screen. Firestore rules scope this to the player's own
/// coach/admin or Super Admin.
final playerHealthMetricsStreamProvider =
    StreamProvider.family<Map<String, dynamic>?, String>((ref, uid) {
  return HealthSyncService.metricsStreamFor(uid);
});
