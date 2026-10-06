import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../core/providers/shared_preferences_provider.dart';
import '../services/health_service.dart';
import '../services/health_sync_service.dart';
import '../services/steps_history_store.dart';
import '../steps/step_service.dart';
import '../steps/step_state.dart';
import '../steps/step_store.dart';
import '../steps/step_tracker.dart';

export '../steps/step_state.dart'
    show StepConfig, kDefaultStepGoal, kMaxStepGoal, kMinStepGoal;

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

/// Today's steps — LIVE, and right.
///
/// All the work is in StepTracker (steps/step_tracker.dart): on Android it
/// shows what the background counter sends the instant it sends it (or
/// listens to the sensor itself when that is switched off); on iPhone it is
/// "steps since midnight" straight from the motion chip. Either way the
/// figure includes the hours the app was closed, and Apple Health / Health
/// Connect lift it when a watch counted more.
///
/// It replaced a version that set "today starts here" at the first reading
/// after the app was opened — so every step before that was lost, which is
/// why the steps screen could sit on 0 at the end of a day of walking.
final stepsProvider = StreamProvider<int>((ref) {
  return StepTracker.instance.watchToday();
});

/// Kept for code that needs a default before settings load.
const int kDailyStepGoal = kDefaultStepGoal;

/// The player's step settings: goal, background counting, walking alerts.
final stepConfigProvider = NotifierProvider<StepConfigNotifier, StepConfig>(
  StepConfigNotifier.new,
);

class StepConfigNotifier extends Notifier<StepConfig> {
  @override
  StepConfig build() =>
      StepStore.configFrom(ref.read(sharedPreferencesProvider));

  Future<void> _apply(StepConfig next) async {
    state = next;
    await StepStore.saveConfig(next);
    // The background counter re-reads its settings (goal on the ongoing
    // notification, alerts on/off) the moment they change.
    StepBackground.send(<String, Object>{'cmd': 'config'});
  }

  Future<void> setGoal(int goal) =>
      _apply(state.copyWith(goal: goal.clamp(kMinStepGoal, kMaxStepGoal)));

  Future<void> setAlerts(bool on) => _apply(state.copyWith(alerts: on));

  /// Keeps the background counter's language in step with the app's.
  Future<void> setLang(String code) async {
    final lang = code == 'en' ? 'en' : 'ar';
    if (lang != state.lang) await _apply(state.copyWith(lang: lang));
  }

  /// Turns counting-with-the-app-closed on or off. Returns whether it is
  /// running afterwards.
  Future<bool> setBackground(bool on) async {
    await _apply(state.copyWith(background: on));
    if (!on) {
      await StepBackground.stop();
      ref.invalidate(stepsProvider);
      return false;
    }
    await StepTracker.instance.ensureBackground();
    ref.invalidate(stepsProvider);
    return StepBackground.isRunning();
  }
}

/// The daily step goal every ring, bar and ratio is measured against.
final stepGoalProvider = Provider<int>((ref) {
  return ref.watch(stepConfigProvider).goal;
});

/// Whether the background counter is running right now.
final stepBackgroundRunningProvider = FutureProvider<bool>((ref) {
  ref.watch(stepConfigProvider);
  return StepBackground.isRunning();
});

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
