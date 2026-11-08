import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:health/health.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// Android only: the Health Connect app is missing or too old to talk to.
  /// On Android 13 and below it is a separate download from the Play Store;
  /// on 14+ it is part of the system but can still need an update. Every
  /// Health Connect call throws until this is fixed, which the screen used
  /// to report as "permission denied" — advice that could never work.
  needsHealthConnect,
}

/// A single heart-rate reading at a point in time — used both for the
/// live value and for building today's trend chart.
class HeartRateSample {
  final DateTime time;
  final int bpm;
  const HeartRateSample(this.time, this.bpm);
}

/// Low / average / high over a window, from EVERY reading in it — not from
/// the thinned-out list the chart draws, which can step right over the
/// single highest beat of a hard set.
class HeartRateRange {
  final int min;
  final int avg;
  final int max;
  const HeartRateRange({required this.min, required this.avg, required this.max});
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

  // ── Data types, per platform ─────────────────────────────────────────────
  //
  // ONE LIST FOR BOTH PLATFORMS WAS THE BUG. SLEEP_IN_BED exists only in
  // Apple Health, and SLEEP_SESSION only in Health Connect. The plugin throws
  // for a type the platform does not have — and it does so for the WHOLE
  // call, not just that type. So on Android every sleep read failed (sleep
  // never showed), and asking for access with the iOS-only type in the list
  // could fail the permission request itself.
  //
  // Each list below is the union; [_available] filters it to what the phone
  // in hand actually supports, using the plugin's own table.

  static const _sleepCandidates = [
    HealthDataType.SLEEP_SESSION, // Health Connect: the whole night
    HealthDataType.SLEEP_IN_BED, // Apple Health: the whole night
    HealthDataType.SLEEP_ASLEEP,
    HealthDataType.SLEEP_DEEP,
    HealthDataType.SLEEP_REM,
    HealthDataType.SLEEP_LIGHT,
    HealthDataType.SLEEP_AWAKE,
  ];

  static const _coreCandidates = [
    HealthDataType.HEART_RATE,
    HealthDataType.STEPS,
    HealthDataType.ACTIVE_ENERGY_BURNED,
  ];

  List<HealthDataType> _available(List<HealthDataType> types) =>
      types.where(_health.isDataTypeAvailable).toList();

  List<HealthDataType> get _sleepTypes => _available(_sleepCandidates);

  List<HealthDataType> get _types =>
      _available([..._coreCandidates, ..._sleepCandidates]);

  List<HealthDataAccess> _readFor(List<HealthDataType> types) =>
      List.filled(types.length, HealthDataAccess.READ);

  // ── Setup ────────────────────────────────────────────────────────────────

  Future<void>? _configured;

  /// The plugin's README: configure() before anything else. It was never
  /// called. Reads still limped along, but every point came back tagged with
  /// an 'unknown' device, and nothing guaranteed the rest would keep working
  /// on the next plugin update. Done once, lazily, and never allowed to throw.
  Future<void> _configure() => _configured ??= () async {
        try {
          await _health.configure();
        } catch (e) {
          debugPrint('HealthService: configure failed: $e');
        }
      }();

  bool _androidReady = false;

  /// True when the plugin can be used on this phone right now.
  ///
  /// On Android every getter throws while Health Connect is missing. That
  /// exception was being swallowed by each reader's catch, so the screen sat
  /// on "--" with no explanation. Checking first is cheaper and keeps the
  /// logs clean. A YES is remembered; a NO is re-asked every time, because
  /// the player may have just installed it from the prompt.
  Future<bool> _ready() async {
    await _configure();
    if (!Platform.isAndroid || _androidReady) return true;
    _androidReady =
        await healthConnectStatus() == HealthConnectSdkStatus.sdkAvailable;
    return _androidReady;
  }

  /// Android: whether Health Connect is installed and usable. iOS has nothing
  /// to install, so it always answers "available".
  Future<HealthConnectSdkStatus?> healthConnectStatus() async {
    if (!Platform.isAndroid) return HealthConnectSdkStatus.sdkAvailable;
    await _configure();
    try {
      return await _health.getHealthConnectSdkStatus();
    } catch (e) {
      debugPrint('HealthService: Health Connect status unknown: $e');
      return null;
    }
  }

  /// Opens the Play Store on Health Connect (install or update).
  Future<void> installHealthConnect() async {
    try {
      await _health.installHealthConnect();
    } catch (e) {
      debugPrint('HealthService: could not open the store: $e');
    }
  }

  // ── "Is a watch linked?" — remembered across launches ────────────────────
  //
  // This used to live only in a session StateProvider, so every cold start
  // forgot the player had ever connected: the connect screen offered to
  // connect again, and nothing refreshed the coach's copy unless the player
  // happened to open the watch screen.

  static const _kLinkedKey = 'health_linked_v1';

  Future<bool> wasLinked() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_kLinkedKey) ?? false;
    } catch (caught) {
      logIgnoredError(caught, 'wearables.health_service');
      return false;
    }
  }

  Future<void> _setLinked(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kLinkedKey, value);
    } catch (e) {
      logIgnoredError(e, 'health_service.setLinked');
    }
  }

  /// Linked AND still allowed. On Android the player can revoke access in
  /// Health Connect's settings at any time, and Health Connect reports that
  /// honestly — so it is checked, and a revoked link is forgotten. iOS will
  /// not say (see [requestAccess]), so there the remembered flag stands.
  Future<bool> isLinked() async {
    if (!await wasLinked()) return false;
    if (!Platform.isAndroid) return true;
    if (!await _ready()) return false;

    // Any one core type is enough: a player who allowed steps but not heart
    // rate is still connected, just to less.
    for (final type in _available(_coreCandidates)) {
      try {
        final ok = await _health.hasPermissions(
          [type],
          permissions: const [HealthDataAccess.READ],
        );
        if (ok ?? false) return true;
      } catch (e) {
        logIgnoredError(e, 'health_service.isLinked');
      }
    }
    await _setLinked(false);
    return false;
  }

  Future<bool> requestPermissions() async {
    final result = await requestAccess();
    return result != HealthAccess.denied &&
        result != HealthAccess.needsHealthConnect;
  }

  /// Asks for health access and reports what happened.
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
    await _configure();
    final types = _types;
    final perms = _readFor(types);

    if (Platform.isAndroid) {
      if (!await _ready()) return HealthAccess.needsHealthConnect;

      // The phone's own step counter (the pedometer fallback). It is NOT a
      // Health Connect permission — refusing it used to end the whole flow
      // here, so a player who said no to "physical activity" could never
      // connect their watch at all.
      try {
        await Permission.activityRecognition.request();
      } catch (e) {
        logIgnoredError(e, 'health_service.requestAccess');
      }

      bool allGranted;
      try {
        // The plugin warns requestAuthorization can hang when everything is
        // already granted — ask first, and only show the sheet if needed.
        final has = await _health.hasPermissions(types, permissions: perms);
        allGranted = (has ?? false) ||
            await _health.requestAuthorization(types, permissions: perms);
      } catch (e) {
        debugPrint('HealthService: Health Connect authorization failed: $e');
        return HealthAccess.denied;
      }

      // Health Connect answers "all granted?" — a player who allowed steps
      // and sleep but not heart rate gets `false` here, though they are very
      // much connected. Real data settles it.
      final hasData = await _hasRecentData();
      if (allGranted || hasData) {
        await _setLinked(true);
        return hasData ? HealthAccess.granted : HealthAccess.noData;
      }
      return HealthAccess.denied;
    }

    try {
      await _health.requestAuthorization(types, permissions: perms);
    } catch (e) {
      debugPrint('HealthService: authorization request failed: $e');
      return HealthAccess.denied;
    }

    if (await _hasRecentData()) {
      await _setLinked(true);
      return HealthAccess.granted;
    }

    // Granted-but-empty and denied are indistinguishable here, and that is
    // precisely the point: the honest thing to tell the user is "we found
    // nothing", not "you refused".
    return HealthAccess.noData;
  }

  /// The read that stands in for a permission check. A week, not a day: a
  /// watch that syncs once every few days would look "empty" over 24 hours
  /// and send the user to fix a setting that was never broken.
  Future<bool> _hasRecentData() async {
    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    try {
      final steps = await _health.getTotalStepsInInterval(weekAgo, now) ?? 0;
      if (steps > 0) return true;
    } catch (e) {
      debugPrint('HealthService: probe (steps) failed: $e');
    }
    // One type per call: a single refused type must not hide the others.
    for (final type in _available([
      HealthDataType.HEART_RATE,
      HealthDataType.ACTIVE_ENERGY_BURNED,
      ..._sleepCandidates,
    ])) {
      try {
        final points = await _health.getHealthDataFromTypes(
          types: [type],
          startTime: weekAgo,
          endTime: now,
        );
        if (points.isNotEmpty) return true;
      } catch (e) {
        logIgnoredError(e, 'health_service.hasRecentData');
      }
    }
    return false;
  }

  // ── Readers ──────────────────────────────────────────────────────────────

  Future<int?> getLatestHeartRate() async {
    if (!await _ready()) return null;
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));

    try {
      final healthData = await _health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE],
        startTime: yesterday,
        endTime: now,
      );

      if (healthData.isEmpty) return null;

      // Sort to get the most recent
      healthData.sort((a, b) => b.dateTo.compareTo(a.dateTo));
      return _bpmOf(healthData.first.value);
    } catch (e) {
      return null;
    }
  }

  Future<int> getTodaySteps() async {
    if (!await _ready()) return 0;
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);

    try {
      // An aggregate query on both platforms — Apple Health and Health
      // Connect de-duplicate phone + watch themselves, so a player carrying
      // both is not counted twice.
      final steps = await _health.getTotalStepsInInterval(midnight, now);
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
    if (!await _ready()) return {};
    final capped = days.clamp(1, 31);
    final now = DateTime.now();
    final result = <String, int>{};

    for (int i = 0; i < capped; i++) {
      final day = DateTime(now.year, now.month, now.day - i);
      final start = day;
      // Today's bucket ends now, not at a midnight that hasn't happened.
      final end = i == 0 ? now : DateTime(day.year, day.month, day.day + 1);

      try {
        final steps = await _health.getTotalStepsInInterval(start, end);
        if (steps != null && steps > 0) {
          final key =
              '${day.year}-${day.month.toString().padLeft(2, '0')}-'
              '${day.day.toString().padLeft(2, '0')}';
          result[key] = steps;
        }
      } catch (caught) {
        logIgnoredError(caught, 'wearables.health_service');
        // One unreadable day should not empty the whole chart.
      }
    }
    return result;
  }

  /// Calories the player has actively burned today, from the watch.
  ///
  /// "Active" excludes basal metabolism — this is movement, not simply being
  /// alive, which is what a "calories burned" figure is expected to mean.
  ///
  /// ONE SOURCE, NOT THE SUM OF ALL. This is a raw sample read, and both
  /// stores hand back every app's samples side by side: an iPhone and an
  /// Apple Watch, or Samsung Health and Google Fit, each logging the same
  /// walk. Adding them all up counted that walk twice. Each source is totalled
  /// on its own and the fullest one is used — the watch, in practice.
  Future<int> getTodayActiveEnergy() async {
    if (!await _ready()) return 0;
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day);

    try {
      final data = await _health.getHealthDataFromTypes(
        types: [HealthDataType.ACTIVE_ENERGY_BURNED],
        startTime: midnight,
        endTime: now,
      );

      final bySource = <String, double>{};
      for (final p in data) {
        final v = p.value;
        final kcal = v is NumericHealthValue
            ? v.numericValue.toDouble()
            : double.tryParse(v.toString()) ?? 0;
        final source = p.sourceId.isNotEmpty ? p.sourceId : p.sourceName;
        bySource[source] = (bySource[source] ?? 0) + kcal;
      }
      if (bySource.isEmpty) return 0;
      return bySource.values.reduce((a, b) => a > b ? a : b).round();
    } catch (e) {
      return 0;
    }
  }

  Future<List<HeartRateSample>> _rawHeartRate(Duration window) async {
    if (!await _ready()) return const [];
    final now = DateTime.now();
    try {
      final data = await _health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE],
        startTime: now.subtract(window),
        endTime: now,
      );
      final samples = <HeartRateSample>[];
      for (final p in data) {
        final bpm = _bpmOf(p.value);
        if (bpm != null && bpm > 0) samples.add(HeartRateSample(p.dateTo, bpm));
      }
      samples.sort((a, b) => a.time.compareTo(b.time));
      return samples;
    } catch (e) {
      return const [];
    }
  }

  /// Heart-rate samples over [window] (default: last 24h), oldest first —
  /// the real trend data behind the day's chart.
  ///
  /// Thinned to at most [maxPoints] by TIME, not by count: the window is cut
  /// into equal slices and each slice shows its average. Picking every n-th
  /// reading (as before) let a workout — when the watch reads every few
  /// seconds — swallow most of the bars, so an hour at the gym looked like
  /// the whole day.
  Future<List<HeartRateSample>> getHeartRateSamples({
    Duration window = const Duration(hours: 24),
    int maxPoints = 24,
  }) async {
    final samples = await _rawHeartRate(window);
    if (samples.length <= maxPoints) return samples;

    final end = DateTime.now();
    final start = end.subtract(window);
    final slice = window.inSeconds / maxPoints;
    final sums = List<int>.filled(maxPoints, 0);
    final counts = List<int>.filled(maxPoints, 0);
    final lastTime = List<DateTime?>.filled(maxPoints, null);

    for (final s in samples) {
      final i = (s.time.difference(start).inSeconds / slice)
          .floor()
          .clamp(0, maxPoints - 1);
      sums[i] += s.bpm;
      counts[i]++;
      lastTime[i] = s.time;
    }

    return [
      for (int i = 0; i < maxPoints; i++)
        if (counts[i] > 0)
          HeartRateSample(lastTime[i]!, (sums[i] / counts[i]).round()),
    ];
  }

  /// Low / average / high over [window], from every reading. null when
  /// there are none.
  Future<HeartRateRange?> getHeartRateRange({
    Duration window = const Duration(hours: 24),
  }) async {
    final samples = await _rawHeartRate(window);
    if (samples.isEmpty) return null;
    var lo = samples.first.bpm, hi = samples.first.bpm, sum = 0;
    for (final s in samples) {
      if (s.bpm < lo) lo = s.bpm;
      if (s.bpm > hi) hi = s.bpm;
      sum += s.bpm;
    }
    return HeartRateRange(
      min: lo,
      avg: (sum / samples.length).round(),
      max: hi,
    );
  }

  /// Best-effort summary of the most recent main sleep ("last night").
  ///
  /// Three things were wrong before, and each one alone could show a wrong
  /// night:
  ///
  ///  * The window was a fixed 20 hours back. Opened at 11pm, it began at 3am
  ///    and cut last night in half. Now it looks back 36 hours, groups the
  ///    records into separate sleeps, and picks the LONGEST one that ended in
  ///    the last 24 hours — so an afternoon nap does not replace the night.
  ///
  ///  * Durations were added up record by record. When two apps both log the
  ///    night (iPhone bedtime + the watch, or a watch + a sleep app), every
  ///    minute was counted twice and a 7-hour night read as 14. Overlaps are
  ///    now merged before measuring.
  ///
  ///  * "Asleep" was taken alone whenever it existed, ignoring the deep, REM
  ///    and light stages — but those are separate records, not part of it, so
  ///    a night logged partly in stages came out short. Every asleep-type
  ///    record now counts toward the total.
  Future<SleepSummary?> getLastNightSleep() async {
    if (!await _ready()) return null;
    final types = _sleepTypes;
    if (types.isEmpty) return null;

    final now = DateTime.now();
    final List<HealthDataPoint> data = [];
    // One type per call, so one unreadable type cannot sink the rest.
    for (final type in types) {
      try {
        data.addAll(await _health.getHealthDataFromTypes(
          types: [type],
          startTime: now.subtract(const Duration(hours: 36)),
          endTime: now,
        ));
      } catch (e) {
        logIgnoredError(e, 'health_service.getLastNightSleep');
      }
    }
    data.removeWhere((p) => !p.dateTo.isAfter(p.dateFrom));
    if (data.isEmpty) return null;

    // Group into separate sleeps: a gap of over 2 hours starts a new one.
    data.sort((a, b) => a.dateFrom.compareTo(b.dateFrom));
    final sleeps = <List<HealthDataPoint>>[];
    DateTime? groupEnd;
    for (final p in data) {
      if (groupEnd == null ||
          p.dateFrom.difference(groupEnd) > const Duration(hours: 2)) {
        sleeps.add([p]);
        groupEnd = p.dateTo;
      } else {
        sleeps.last.add(p);
        if (p.dateTo.isAfter(groupEnd)) groupEnd = p.dateTo;
      }
    }

    DateTime endOf(List<HealthDataPoint> g) =>
        g.map((p) => p.dateTo).reduce((a, b) => a.isAfter(b) ? a : b);
    DateTime startOf(List<HealthDataPoint> g) =>
        g.map((p) => p.dateFrom).reduce((a, b) => a.isBefore(b) ? a : b);

    final dayAgo = now.subtract(const Duration(hours: 24));
    final recent = sleeps.where((g) => endOf(g).isAfter(dayAgo)).toList();
    if (recent.isEmpty) return null;
    recent.sort((a, b) =>
        endOf(b).difference(startOf(b)).compareTo(endOf(a).difference(startOf(a))));
    final night = recent.first;

    Duration span(Set<HealthDataType> kinds) =>
        _unionLength(night.where((p) => kinds.contains(p.type)));

    const asleepKinds = {
      HealthDataType.SLEEP_ASLEEP,
      HealthDataType.SLEEP_DEEP,
      HealthDataType.SLEEP_REM,
      HealthDataType.SLEEP_LIGHT,
    };
    final deep = span({HealthDataType.SLEEP_DEEP});
    final rem = span({HealthDataType.SLEEP_REM});
    final light = span({HealthDataType.SLEEP_LIGHT});
    final awake = span({HealthDataType.SLEEP_AWAKE});
    final envelope =
        span({HealthDataType.SLEEP_IN_BED, HealthDataType.SLEEP_SESSION});

    // Asleep records first; failing those (a device that only logs "in bed"
    // or a bare session), the night minus the time spent awake.
    var totalAsleep = span(asleepKinds);
    if (totalAsleep == Duration.zero) totalAsleep = envelope - awake;
    if (totalAsleep.isNegative) totalAsleep = Duration.zero;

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
      bedtime: startOf(night),
      wakeTime: endOf(night),
      quality: quality,
    );
  }

  /// Total time covered by [points], with overlaps counted once.
  static Duration _unionLength(Iterable<HealthDataPoint> points) {
    final spans = points.map((p) => (p.dateFrom, p.dateTo)).toList()
      ..sort((a, b) => a.$1.compareTo(b.$1));
    var total = Duration.zero;
    DateTime? curStart, curEnd;
    for (final (s, e) in spans) {
      if (curEnd == null || s.isAfter(curEnd)) {
        if (curStart != null) total += curEnd!.difference(curStart);
        curStart = s;
        curEnd = e;
      } else if (e.isAfter(curEnd)) {
        curEnd = e;
      }
    }
    if (curStart != null) total += curEnd!.difference(curStart);
    return total;
  }

  static int? _bpmOf(HealthValue v) {
    if (v is NumericHealthValue) return v.numericValue.toInt();
    return int.tryParse(v.toString());
  }
}

final healthService = HealthService();
