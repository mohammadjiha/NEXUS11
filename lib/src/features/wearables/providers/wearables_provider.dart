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

/// Today's steps — LIVE.
///
/// A StreamProvider, not a FutureProvider. That single word is what was wrong:
/// a FutureProvider computes once and caches the answer for the life of the
/// provider, so the screen showed whatever the sensor happened to say the first
/// time it was opened and then never moved again. Walking did nothing.
/// Reopening the screen did nothing either — the cache outlives the route.
///
/// Health FIRST, then the sensor: a watch counts steps taken while the phone
/// sits on a desk, and Apple Health already aggregates the iPhone's own sensor.
/// But Health is a one-shot read, so once it has answered, this keeps listening
/// to the phone's pedometer and emits whenever it ticks.
///
/// HIGHEST WINS, not latest. Both sources are running totals for the same day,
/// so a smaller number arriving later means one of them lost data — not that
/// the player un-walked. Latest-wins would let the counter visibly jump
/// backwards.
final stepsProvider = StreamProvider<int>((ref) async* {
  var best = 0;

  try {
    best = await healthService.getTodaySteps();
  } catch (_) {
    // Health unavailable is not an error worth failing the whole stream over;
    // the sensor below is the fallback that exists precisely for this.
  }

  if (best > 0) {
    await StepsHistoryStore.instance.record(DateTime.now(), best);
  }
  // Emit immediately either way, so the UI leaves its loading state even on a
  // phone that will not report a step until the player physically moves.
  yield best;

  // The sensor can emit once per FOOTFALL. Writing the history blob on each
  // one would re-encode a year of daily rows to disk every step the player
  // takes, so persistence is throttled. Nothing is lost by waiting: every
  // value is a running total for today and the store keeps the highest, so
  // one write a minute records exactly what a write per step would have.
  var lastPersist = DateTime.now();
  const persistEvery = Duration(seconds: 60);

  await for (final fromSensor in PedometerService.instance.todayStepsStream()) {
    if (fromSensor <= best) continue;
    best = fromSensor;

    // The SCREEN updates on every tick — only the disk write is throttled.
    yield best;

    final now = DateTime.now();
    if (now.difference(lastPersist) >= persistEvery) {
      lastPersist = now;
      await StepsHistoryStore.instance.record(now, best);
    }
  }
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
  // Deliberately NOT watching stepsProvider.
  //
  // It used to `await ref.watch(stepsProvider.future)` so today's bar would be
  // fresh. Once that provider became a live stream, the dependency turned into
  // a trap: every emission — potentially every step — would rebuild this
  // provider, and rebuilding it means up to 31 sequential HealthKit queries.
  // Walking down a corridor would have fired hundreds of them.
  //
  // Today's live figure is merged into the chart by the screen instead, which
  // costs nothing.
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
