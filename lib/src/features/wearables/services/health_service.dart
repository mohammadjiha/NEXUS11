import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:health/health.dart';
import 'package:permission_handler/permission_handler.dart';

/// The outcome of asking for health access.
enum HealthAccess {
  /// Data came back (or Health Connect said yes) — we are reading.
  granted,

  /// Explicitly refused. Only Android can ever report this; see
  /// [HealthService.requestAccess] for why iOS cannot.
  denied,

  /// Access may well be granted, but there is nothing to read. On iOS this is
  /// the common case for a non-Apple watch whose companion app has not been
  /// set to write into Apple Health.
  noData,
}

/// A single heart-rate reading at a point in time — used both for the
/// live value and for building today's trend chart.
class HeartRateSample {
  final DateTime time;
  final int bpm;
  const HeartRateSample(this.time, this.bpm);
}

/// A summary of the most recent sleep session (usually "last night"),
/// built from whatever sleep-stage data the connected platform actually
/// reports. Not every watch/phone reports stage breakdown (deep/REM/light)
/// — only [totalAsleep] and [bedtime]/[wakeTime] are guaranteed meaningful;
/// the stage durations are zero when unavailable.
class SleepSummary {
  final Duration totalAsleep;
  final Duration deep;
  final Duration rem;
  final Duration light;
  final Duration awake;
  final DateTime? bedtime;
  final DateTime? wakeTime;
  final String quality; // 'excellent' | 'good' | 'poor'

  const SleepSummary({
    required this.totalAsleep,
    required this.deep,
    required this.rem,
    required this.light,
    required this.awake,
    required this.bedtime,
    required this.wakeTime,
    required this.quality,
  });

  bool get hasStageBreakdown => deep + rem + light > Duration.zero;
}

class HealthService {
  final Health _health = Health();

  static const _sleepTypes = [
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_AWAKE,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_REM,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_IN_BED,
  ];

  /// What actually happened when we asked for health access.
  ///
  /// Three outcomes, not two — see [requestAccess].
  static const _types = [
    HealthDataType.HEART_RATE,
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
    ..._sleepTypes,
  ];

  Future<bool> requestPermissions() async {
    final result = await requestAccess();
    return result != HealthAccess.denied;
  }

  /// Asks for health access and reports which of THREE things happened.
  ///
  /// WHY THIS IS NOT A BOOLEAN
  /// ─────────────────────────
  /// On iOS, HealthKit NEVER tells an app whether READ access was granted.
  /// That is deliberate: if an app could detect that you refused to share your
  /// heart rate, the refusal itself would leak information about you. So
  /// requestAuthorization() returns the same thing whether you tapped Allow or
  /// Don't Allow.
  ///
  /// The screen used to treat `false` as "permission denied" and show a red
  /// error saying so. It was wrong in both directions: it accused users who
  /// had granted everything, and it stayed silent about the real, common
  /// case — access granted, but Apple Health is EMPTY because the watch's own
  /// app (Mi Fitness, Zepp, Garmin Connect…) has not been told to write there.
  ///
  /// So on iOS we ignore the return value and go read. Data coming back is the
  /// only proof of access that platform offers.
  Future<HealthAccess> requestAccess() async {
    if (Platform.isAndroid) {
      // Health Connect DOES report the grant honestly, so Android keeps the
      // straightforward answer.
      final activityPermission = await Permission.activityRecognition.request();
      if (activityPermission.isDenied) return HealthAccess.denied;

      final ok = await _health.requestAuthorization(
        _types,
        permissions: _types.map((e) => HealthDataAccess.READ).toList(),
      );
      return ok ? HealthAccess.granted : HealthAccess.denied;
    }

    try {
      await _health.requestAuthorization(
        _types,
        permissions: _types.map((e) => HealthDataAccess.READ).toList(),
      );
    } catch (e) {
      debugPrint('HealthService: authorization request failed: $e');
      return HealthAccess.denied;
    }

    // The read that stands in for a permission check. A week, not a day: a
    // watch that syncs once every few days would look "empty" over 24 hours
    // and send the user to fix a setting that was never broken.
    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    try {
      final steps = await _health.getTotalStepsInInterval(weekAgo, now) ?? 0;
      if (steps > 0) return HealthAccess.granted;

      final other = await _health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE, HealthDataType.SLEEP_ASLEEP],
        startTime: weekAgo,
        endTime: now,
      );
      if (other.isNotEmpty) return HealthAccess.granted;
    } catch (e) {
      debugPrint('HealthService: probe read failed: $e');
    }

    // Granted-but-empty and denied are indistinguishable here, and that is
    // precisely the point: the honest thing to tell the user is "we found
    // nothing", not "you refused".
    return HealthAccess.noData;
  }

  Future<int?> getLatestHeartRate() async {
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));

    try {
      List<HealthDataPoint> healthData = await _health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE],
        startTime: yesterday,
        endTime: now,
      );

      if (healthData.isEmpty) return null;

      // Sort to get the most recent
      healthData.sort((a, b) => b.dateTo.compareTo(a.dateTo));
      final latest = healthData.first.value;
      
      // newer health package versions use NumericHealthValue
      if (latest is NumericHealthValue) {
        return latest.numericValue.toInt();
      }
      return int.tryParse(latest.toString());
    } catch (e) {
      return null;
    }
  }

  Future<int> getTodaySteps() async {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);

    try {
      int? steps = await _health.getTotalStepsInInterval(midnight, now);
      return steps ?? 0;
    } catch (e) {
      return 0;
    }
  }

  /// Steps per day for the last [days] days, ending today.
  ///
  /// Keyed 'YYYY-MM-DD'. Days the platform has no data for are ABSENT from the
  /// map rather than present as 0 — a day before the player owned the watch is
  /// not a day they took no steps, and the chart draws the two differently.
  ///
  /// One platform query per day, because getTotalStepsInInterval aggregates
  /// over whatever window it is given and there is no bucketed variant exposed
  /// by the package. That is why [days] is capped: at 365 this would be 365
  /// round trips to HealthKit and the screen would sit spinning.
  Future<Map<String, int>> getStepsPerDay({int days = 30}) async {
    final capped = days.clamp(1, 31);
    final now = DateTime.now();
    final result = <String, int>{};

    for (int i = 0; i < capped; i++) {
      final day = DateTime(now.year, now.month, now.day - i);
      final start = day;
      // Today's bucket ends now, not at a midnight that hasn't happened.
      final end = i == 0 ? now : day.add(const Duration(days: 1));

      try {
        final steps = await _health.getTotalStepsInInterval(start, end);
        if (steps != null && steps > 0) {
          final key =
              '${day.year}-${day.month.toString().padLeft(2, '0')}-'
              '${day.day.toString().padLeft(2, '0')}';
          result[key] = steps;
        }
      } catch (_) {
        // One unreadable day should not empty the whole chart.
      }
    }
    return result;
  }

  /// Calories the player has actively burned today, from the watch.
  ///
  /// ACTIVE_ENERGY_BURNED was already in requestPermissions()'s type list but
  /// nothing ever read it, so the grant was being asked for and then wasted.
  /// "Active" excludes basal metabolism — this is movement, not simply being
  /// alive, which is what a "calories burned" figure is expected to mean.
  Future<int> getTodayActiveEnergy() async {
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);

    try {
      final data = await _health.getHealthDataFromTypes(
        types: [HealthDataType.ACTIVE_ENERGY_BURNED],
        startTime: midnight,
        endTime: now,
      );

      var total = 0.0;
      for (final p in data) {
        final v = p.value;
        if (v is NumericHealthValue) {
          total += v.numericValue.toDouble();
        } else {
          total += double.tryParse(v.toString()) ?? 0;
        }
      }
      return total.round();
    } catch (e) {
      return 0;
    }
  }

  /// Heart-rate samples over [window] (default: last 24h), oldest first —
  /// the real trend data behind the day's chart. Downsampled to at most
  /// [maxPoints] evenly-spaced samples so the chart stays readable even
  /// when the device reports a reading every few minutes.
  Future<List<HeartRateSample>> getHeartRateSamples({
    Duration window = const Duration(hours: 24),
    int maxPoints = 24,
  }) async {
    final now = DateTime.now();
    final start = now.subtract(window);

    try {
      final data = await _health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE],
        startTime: start,
        endTime: now,
      );

      final samples = <HeartRateSample>[];
      for (final p in data) {
        final v = p.value;
        int? bpm;
        if (v is NumericHealthValue) {
          bpm = v.numericValue.toInt();
        } else {
          bpm = int.tryParse(v.toString());
        }
        if (bpm != null && bpm > 0) {
          samples.add(HeartRateSample(p.dateTo, bpm));
        }
      }
      samples.sort((a, b) => a.time.compareTo(b.time));
      if (samples.length <= maxPoints) return samples;

      // Evenly-spaced downsample rather than truncation, so the chart still
      // spans the full requested window.
      final step = samples.length / maxPoints;
      final downsampled = <HeartRateSample>[];
      for (int i = 0; i < maxPoints; i++) {
        downsampled.add(samples[(i * step).floor()]);
      }
      return downsampled;
    } catch (e) {
      return [];
    }
  }

  /// Best-effort summary of the most recent sleep session. Looks back 20h
  /// so it reliably covers "last night" regardless of what time it's
  /// currently called. Returns null if no sleep data is available at all
  /// (e.g. permission not granted, or the connected source doesn't track
  /// sleep).
  Future<SleepSummary?> getLastNightSleep() async {
    final now = DateTime.now();
    final start = now.subtract(const Duration(hours: 20));

    try {
      final data = await _health.getHealthDataFromTypes(
        types: _sleepTypes,
        startTime: start,
        endTime: now,
      );
      if (data.isEmpty) return null;

      Duration sumFor(HealthDataType type) {
        var total = Duration.zero;
        for (final p in data.where((p) => p.type == type)) {
          final d = p.dateTo.difference(p.dateFrom);
          if (!d.isNegative) total += d;
        }
        return total;
      }

      final asleep = sumFor(HealthDataType.SLEEP_ASLEEP);
      final deep = sumFor(HealthDataType.SLEEP_DEEP);
      final rem = sumFor(HealthDataType.SLEEP_REM);
      final light = sumFor(HealthDataType.SLEEP_LIGHT);
      final awake = sumFor(HealthDataType.SLEEP_AWAKE);
      final inBed = sumFor(HealthDataType.SLEEP_IN_BED);

      // Prefer the platform's own "asleep" total; fall back to summing
      // stages, then to in-bed time minus awake time, in that order.
      var totalAsleep = asleep;
      if (totalAsleep == Duration.zero) {
        final stageSum = deep + rem + light;
        totalAsleep = stageSum > Duration.zero ? stageSum : (inBed - awake);
      }
      if (totalAsleep.isNegative) totalAsleep = Duration.zero;

      final allTimes = data.expand((p) => [p.dateFrom, p.dateTo]).toList()
        ..sort();
      final bedtime = allTimes.isNotEmpty ? allTimes.first : null;
      final wakeTime = allTimes.isNotEmpty ? allTimes.last : null;

      final hours = totalAsleep.inMinutes / 60.0;
      final String quality;
      if (hours >= 7 && awake.inMinutes <= 30) {
        quality = 'excellent';
      } else if (hours >= 6) {
        quality = 'good';
      } else {
        quality = 'poor';
      }

      return SleepSummary(
        totalAsleep: totalAsleep,
        deep: deep,
        rem: rem,
        light: light,
        awake: awake,
        bedtime: bedtime,
        wakeTime: wakeTime,
        quality: quality,
      );
    } catch (e) {
      return null;
    }
  }
}

final healthService = HealthService();
