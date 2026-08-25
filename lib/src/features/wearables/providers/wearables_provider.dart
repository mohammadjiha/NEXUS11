import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../services/health_service.dart';
import '../services/health_sync_service.dart';
import '../services/pedometer_service.dart';
import '../services/steps_history_store.dart';

/// Whether the player has granted Apple Health / Health Connect permissions
/// this session. Not persisted — re-checked each app launch by attempting
/// requestPermissions() again (the OS remembers the actual grant either way).
final connectedWearableProvider = StateProvider<bool>((ref) => false);

final heartRateProvider = FutureProvider<int?>((ref) async {
  return healthService.getLatestHeartRate();
});

/// Today's steps, from whichever source can actually answer.
///
/// Health FIRST: a watch counts steps taken while the phone is on a desk, and
/// Apple Health on iPhone already aggregates the phone's own sensor anyway. The
/// pedometer is the fallback, not the preference.
///
/// The fallback exists because Health Connect on Android is a store, not a
/// sensor — it stays empty unless some other app writes to it, which left the
/// Steps axis permanently blank for players without Google Fit or a watch.
///
/// Returns 0 only when a source answered and the answer was zero. When nothing
/// can measure, this yields 0 as well — _stepsAxis treats 0 as "not measured"
/// and greys the axis rather than scoring the player badly for it.
final stepsProvider = FutureProvider<int>((ref) async {
  final fromHealth = await healthService.getTodaySteps();
  if (fromHealth > 0) {
    // Written down before returning, so the steps chart has a yesterday
    // tomorrow. Nothing else records daily step counts.
    await StepsHistoryStore.instance.record(DateTime.now(), fromHealth);
    return fromHealth;
  }

  final fromSensor = await PedometerService.instance.getTodaySteps();
  if (fromSensor != null && fromSensor > 0) {
    await StepsHistoryStore.instance.record(DateTime.now(), fromSensor);
  }
  return fromSensor ?? 0;
});

/// The step goal every ratio and ring on the screen is measured against.
///
/// 10,000 is a convention, not a clinical threshold — it comes from a 1960s
/// Japanese pedometer's brand name. It is kept because it is the number
/// players already expect, and it lives here so the radar axis and the detail
/// ring cannot drift apart.
const int kDailyStepGoal = 10000;

/// Steps per day over the last [days] days, newest last.
///
/// TWO SOURCES, MERGED. Apple Health / Health Connect is asked first because
/// it can speak about the past; the local store fills in the days it has no
/// answer for. Health wins any day both know about, since it aggregates every
/// device the player owns while the store only ever saw this phone.
///
/// Days neither source knows are simply MISSING from the returned map. The
/// chart leaves a gap there instead of drawing a zero-height bar, because
/// "we weren't measuring" and "you didn't move" are different facts.
final stepsHistoryProvider =
    FutureProvider.family<Map<String, int>, int>((ref, days) async {
  // Depend on today's reading so the chart refreshes with it — and so today's
  // value is recorded before the merge below goes looking for it.
  await ref.watch(stepsProvider.future);

  final local = await StepsHistoryStore.instance.read();
  final fromHealth = await healthService.getStepsPerDay(days: days);

  final merged = <String, int>{...local, ...fromHealth};

  // Trim to the window. String keys are 'YYYY-MM-DD', so a lexical compare is
  // a chronological one.
  final now = DateTime.now();
  final cutoff = StepsHistoryStore.dayKey(
    DateTime(now.year, now.month, now.day - (days - 1)),
  );
  merged.removeWhere((k, _) => k.compareTo(cutoff) < 0);

  return merged;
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
