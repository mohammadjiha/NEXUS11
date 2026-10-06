import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../services/health_service.dart';
import '../services/health_sync_service.dart';
import '../services/pedometer_service.dart';
import '../services/steps_history_store.dart';

/// Whether the player has granted Apple Health / Health Connect permissions
/// this session. Set by the connect screen the moment access is confirmed;
/// [wearableLinkedProvider] is the remembered-across-launches answer.
final connectedWearableProvider = StateProvider<bool>((ref) => false);

/// Whether a watch was linked on this phone before — remembered across app
/// launches, and on Android re-checked against Health Connect (which reports
/// a revoked grant honestly). See HealthService.isLinked.
final wearableLinkedProvider = FutureProvider<bool>((ref) async {
  return healthService.isLinked();
});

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
  var bestDay = StepsHistoryStore.dayKey(DateTime.now());

  try {
    best = await healthService.getTodaySteps();
  } catch (_) {
    // Health unavailable is not an error worth failing the whole stream over;
    // the sensor below is the fallback that exists precisely for this.
  }

  // What this phone already counted today. The provider is restarted when
  // the app comes back to the foreground (to pick up new watch steps); for
  // a player whose steps exist ONLY on the phone sensor, starting from the
  // Health figure alone would show a smaller number until their next step.
  final local = (await StepsHistoryStore.instance.read())[bestDay] ?? 0;
  if (local > best) best = local;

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
    // Past midnight the sensor starts again from 0. Without this the running
    // maximum stayed on YESTERDAY's total, and the counter showed it as
    // today's until the player out-walked their whole previous day.
    final today = StepsHistoryStore.dayKey(DateTime.now());
    if (today != bestDay) {
      bestDay = today;
      best = 0;
    }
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

/// Low / average / high over the last 24h, from every reading.
final heartRateRangeProvider = FutureProvider<HeartRateRange?>((ref) async {
  return healthService.getHeartRateRange();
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

/// Re-reads every watch-derived number on the next watch.
///
/// The readers above are FutureProviders: each computes once and is then
/// cached for the life of the app. So the heart rate, sleep and calories on
/// the home screen were whatever the watch had said at launch — a player who
/// left the app open in the background all day came back to the morning's
/// numbers. Called when the app returns to the foreground (throttled by
/// HealthSyncService.syncIfDue) and by the watch screen's sync button.
extension WearableRefresh on WidgetRef {
  void refreshWearableReads() {
    invalidate(heartRateProvider);
    invalidate(heartRateSamplesProvider);
    invalidate(heartRateRangeProvider);
    invalidate(sleepSummaryProvider);
    invalidate(activeEnergyProvider);
    invalidate(stepsProvider);
    invalidate(wearableLinkedProvider);
  }
}
