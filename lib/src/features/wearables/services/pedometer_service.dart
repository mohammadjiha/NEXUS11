import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Today's steps from the phone's own step counter.
///
/// WHY THIS EXISTS
/// ───────────────
/// health_service already reads steps, but only from Apple Health or Health
/// Connect. On Android that is a STORE, not a sensor: Health Connect counts
/// nothing by itself and stays empty unless Google Fit, Samsung Health or a
/// watch writes into it. A player with none of those sees an empty Steps axis
/// forever, while the phone in their pocket has been counting the whole time.
///
/// THE COUNTER IS CUMULATIVE, NOT DAILY
/// ────────────────────────────────────
/// This is the part that makes a naive implementation wrong. The platform
/// pedometer reports steps **since the device last booted** — a number that
/// only ever grows and can be in the hundreds of thousands. Reading it and
/// calling it "today" would show a player 240,000 steps.
///
/// So the first reading of each day is stored as that day's baseline, and
/// today's total is `current - baseline`.
class PedometerService {
  PedometerService._();
  static final PedometerService instance = PedometerService._();

  static const _kBaselineKey = 'pedometer_day_baseline';
  static const _kBaselineDateKey = 'pedometer_day_baseline_date';

  bool _askedThisRun = false;

  /// Android needs the runtime permission; iOS gates Core Motion behind
  /// NSMotionUsageDescription and prompts on first read.
  ///
  /// Asked at most once per app run. The steps stream is now restarted each
  /// time the app comes back to the foreground (to pick up new watch data),
  /// and calling request() every time would put the same dialog back in
  /// front of a player who had just said no.
  Future<bool> ensurePermission() async {
    if (!Platform.isAndroid) return true;
    if (_askedThisRun) {
      return (await Permission.activityRecognition.status).isGranted;
    }
    _askedThisRun = true;
    final status = await Permission.activityRecognition.request();
    return status.isGranted;
  }

  /// Steps taken today, or null when the sensor cannot answer.
  ///
  /// null, not 0. A phone with no step counter, a denied permission and a day
  /// spent sitting still are three different facts, and only the last one is
  /// "zero steps". The Steps axis greys itself out on null and would otherwise
  /// score the player badly for the app's own inability to measure.
  Future<int?> getTodaySteps() async {
    if (!await ensurePermission()) return null;

    try {
      final event = await Pedometer.stepCountStream.first.timeout(
        // Some devices deliver nothing until the user physically moves. A
        // pending future would leave the axis stuck loading, so it is capped.
        const Duration(seconds: 5),
      );
      return await _todayFromCumulative(event.steps);
    } catch (e) {
      debugPrint('PedometerService: step count unavailable: $e');
      return null;
    }
  }

  /// Today's steps, re-emitted every time the sensor ticks.
  ///
  /// WHY A STREAM AND NOT THE SNAPSHOT ABOVE
  /// ───────────────────────────────────────
  /// getTodaySteps() takes ONE reading. Behind a FutureProvider that means the
  /// number is computed once and then cached for the life of the provider — so
  /// the screen showed whatever the count was the first time it was opened and
  /// never moved again, no matter how far the player walked. Reopening the
  /// screen did not help either; the cache outlives the route.
  ///
  /// The platform pedometer is already a stream. Listening to it is what makes
  /// the figure live.
  Stream<int> todayStepsStream() async* {
    if (!await ensurePermission()) return;

    yield* Pedometer.stepCountStream.asyncMap(
      (event) => _todayFromCumulative(event.steps),
    );
  }

  /// The resolved baseline, held in memory.
  ///
  /// The stream above can emit on every single step. Reopening
  /// SharedPreferences that often would be disk I/O per footfall, so the
  /// baseline is read from disk once per day and kept here after that.
  int? _baseline;
  String? _baselineDate;

  /// Turns the since-boot counter into a since-midnight one.
  Future<int> _todayFromCumulative(int cumulative) async {
    final now = DateTime.now();
    final todayKey =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';

    // Fast path: same day, baseline already known. No disk, no await that
    // matters — this is the branch almost every emission takes.
    if (_baselineDate == todayKey && _baseline != null) {
      final diff = cumulative - _baseline!;
      if (diff >= 0) return diff;
      // Counter went backwards → the device rebooted. Fall through and
      // re-baseline against the new, smaller total.
    }

    final prefs = await SharedPreferences.getInstance();

    final savedDate = prefs.getString(_kBaselineDateKey);
    var baseline = prefs.getInt(_kBaselineKey);

    // A new day, or the first ever reading: whatever the counter says now is
    // today's zero.
    //
    // The first day after installing therefore under-reports — steps taken
    // before the app first looked are not recoverable, because the phone only
    // reports a running total and not when each step happened. It corrects
    // itself at midnight.
    if (savedDate != todayKey || baseline == null) {
      baseline = cumulative;
      _baseline = cumulative;
      _baselineDate = todayKey;
      await prefs.setInt(_kBaselineKey, cumulative);
      await prefs.setString(_kBaselineDateKey, todayKey);
      return 0;
    }

    // The counter went BACKWARDS, which means the device rebooted and the
    // since-boot total restarted at zero. Re-baseline rather than return a
    // negative number.
    if (cumulative < baseline) {
      _baseline = cumulative;
      _baselineDate = todayKey;
      await prefs.setInt(_kBaselineKey, cumulative);
      return cumulative;
    }

    _baseline = baseline;
    _baselineDate = todayKey;
    return cumulative - baseline;
  }
}
