import 'dart:async';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ios_step_channel.dart';
import 'step_core.dart';
import 'step_notifier.dart';
import 'step_state.dart';
import 'step_store.dart';

const _kServiceId = 4711;

/// Meta-data name in AndroidManifest.xml pointing at @drawable/ic_stat_nexus,
/// so the ongoing notification shows the NEXUS mark, not the launcher icon.
const _kIconMeta = 'com.veltrionnexus.core.STEPS_ICON';

/// Entry point of the background isolate. Must stay top-level and keep the
/// pragma, or release builds tree-shake it and the service starts with
/// nothing to run.
@pragma('vm:entry-point')
void nexusStepServiceEntry() {
  FlutterForegroundTask.setTaskHandler(StepTaskHandler());
}

/// Counts steps with the app closed.
///
/// ANDROID: a foreground service ("health" type) with an ongoing
/// notification showing today's count. It listens to the phone's step
/// sensor all day — which is what makes the count exact: it is still
/// listening at midnight, so it knows precisely where the new day starts,
/// and it never depends on when the player happened to open the app.
///
/// iOS: Apple does not allow an app to run continuously. The same handler
/// is woken every 15+ minutes by iOS and asks the motion chip for "steps
/// since midnight" (which the chip counts by itself regardless), then
/// decides which notifications are due.
///
/// Either way this handler is the single place that sends the walking
/// notifications while it runs, so the app never sends a duplicate.
class StepTaskHandler extends TaskHandler {
  StepState? _s;
  StepConfig _cfg = const StepConfig();
  StreamSubscription<StepCount>? _sensor;
  bool _gotReading = false;

  Future<void> _queue = Future<void>.value();

  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
  bool _dirty = false;

  int _shownSteps = -1;
  int _shownGoal = -1;
  DateTime _lastNotif = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _notifFlush;

  /// Writes are throttled: the sensor can fire on every footstep, and the
  /// count itself is never lost between writes on Android (it is re-derived
  /// from the hardware counter) — only the reference point must be saved at
  /// once, and that is forced whenever it changes.
  static const _saveEvery = Duration(seconds: 20);

  /// The ongoing notification is redrawn at most this often while walking.
  static const _notifEvery = Duration(seconds: 2);

  /// Everything below runs one job at a time: sensor events, the minute
  /// tick and messages from the app all read-modify-write the same state.
  void _serial(Future<void> Function() job) {
    _queue = _queue.then((_) async {
      try {
        await job();
      } catch (e) {
        debugPrint('StepService: $e');
      }
    });
  }

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    _cfg = await StepStore.loadConfig();
    await StepNotifier.init(ownIsolate: true, lang: _cfg.lang);

    final now = DateTime.now();
    _s = StepCore.rollover(await StepStore.loadState(now), now);

    if (Platform.isAndroid) {
      _sensor = Pedometer.stepCountStream.listen(
        (e) => _serial(() => _onRaw(e.steps)),
        onError: (Object e) => debugPrint('StepService: sensor: $e'),
        cancelOnError: false,
      );
    }
    _serial(_tick);
  }

  Future<void> _onRaw(int raw) async {
    _gotReading = true;
    final now = DateTime.now();
    final before = _s!;
    await _commit(before, StepCore.applyRaw(before, raw, now), now);
  }

  /// Once a minute (Android) / whenever iOS wakes us.
  Future<void> _tick() async {
    final now = DateTime.now();
    _cfg = await StepStore.loadConfig();

    final before = _s!;
    var s = before;
    if (Platform.isIOS) {
      // The open app writes too (its live count); start from the higher.
      s = StepState.merge(s, await StepStore.loadState(now));
      final q = await IosStepChannel.query();
      s = q != null
          ? StepCore.applyToday(s, q.steps, now, forDay: q.day)
          : StepCore.rollover(s, now);
    } else if (_gotReading) {
      // We are listening, so the last counter value we hold is current —
      // which is what lets midnight be measured exactly.
      s = StepCore.tracked(s, now);
    } else {
      s = StepCore.rollover(s, now);
    }

    await _commit(before, s, now, includeIdle: true, forceSave: _dirty);
  }

  Future<void> _commit(
    StepState before,
    StepState after,
    DateTime now, {
    bool includeIdle = false,
    bool forceSave = false,
  }) async {
    // A day just ended: its final count goes into the history chart.
    if (before.day != after.day && before.today > 0) {
      await StepStore.recordDay(before.day, before.today);
    }

    final (withAlerts, alerts) = StepCore.dueAlerts(
      after,
      _cfg,
      now,
      includeIdle: includeIdle,
    );
    _s = withAlerts;
    for (final a in alerts) {
      await StepNotifier.show(a);
    }

    final important = forceSave ||
        alerts.isNotEmpty ||
        before.day != withAlerts.day ||
        before.base != withAlerts.base;
    if (important || now.difference(_lastSave) >= _saveEvery) {
      await _save(now);
    } else if (withAlerts.today != before.today) {
      _dirty = true;
    }

    if (withAlerts.today != before.today || before.day != withAlerts.day) {
      _publish();
    }
    await _refreshNotification(now);
  }

  Future<void> _save(DateTime now) async {
    final s = _s;
    if (s == null) return;
    _s = await StepStore.saveState(s);
    if (_s!.today > 0) await StepStore.recordDay(_s!.day, _s!.today);
    _lastSave = now;
    _dirty = false;
  }

  void _publish() {
    final s = _s;
    if (s == null) return;
    FlutterForegroundTask.sendDataToMain(<String, Object>{
      'type': 'steps',
      'day': s.day,
      'steps': s.today,
      'goal': _cfg.goal,
    });
  }

  /// Android's ongoing notification: today's count and the goal.
  Future<void> _refreshNotification(DateTime now, {bool force = false}) async {
    if (!Platform.isAndroid) return;
    final s = _s;
    if (s == null) return;
    if (!force && s.today == _shownSteps && _cfg.goal == _shownGoal) return;

    if (!force && now.difference(_lastNotif) < _notifEvery) {
      // Too soon — draw the latest figure once the window has passed, so
      // the last steps of a walk are never left off the notification.
      _notifFlush ??= Timer(_notifEvery, () {
        _notifFlush = null;
        _serial(() => _refreshNotification(DateTime.now(), force: true));
      });
      return;
    }

    final (title, body) = StepCore.liveText(s.today, _cfg.goal, _cfg.lang);
    await FlutterForegroundTask.updateService(
      notificationTitle: title,
      notificationText: body,
    );
    _shownSteps = s.today;
    _shownGoal = _cfg.goal;
    _lastNotif = now;
  }

  @override
  void onRepeatEvent(DateTime timestamp) => _serial(_tick);

  /// Messages from the app.
  @override
  void onReceiveData(Object data) {
    if (data is! Map) return;
    switch (data['cmd']) {
      case 'ping':
        // The app just opened a screen: send it the current figure.
        _serial(() async {
          _publish();
        });
      case 'config':
        _serial(() async {
          _cfg = await StepStore.loadConfig();
          await _refreshNotification(DateTime.now(), force: true);
          _publish();
        });
      case 'anchor':
        final steps = data['steps'];
        final day = data['day'];
        if (steps is int && day is String) {
          _serial(() async {
            final now = DateTime.now();
            if (day != stepDayKey(now)) return;
            final before = _s!;
            await _commit(
              before,
              StepCore.anchor(before, steps, now),
              now,
              forceSave: true,
            );
            _publish();
          });
        }
    }
  }

  @override
  void onNotificationPressed() {
    FlutterForegroundTask.launchApp();
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _sensor?.cancel();
    _sensor = null;
    _notifFlush?.cancel();
    await _queue;
    if (_s != null) await _save(DateTime.now());
  }
}

/// Starting and stopping the background counter, from the app.
class StepBackground {
  const StepBackground._();

  /// Android: the "health" foreground service declared in
  /// AndroidManifest.xml. Google Play needs a Foreground service permissions
  /// declaration (with a video) for it. Setting this to false falls back to
  /// counting while the app is open; remove the service and
  /// FOREGROUND_SERVICE_HEALTH from the manifest too in that case.
  static const androidEnabled = true;

  /// Whether this phone can count with the app closed.
  static bool get available =>
      Platform.isIOS || (Platform.isAndroid && androidEnabled);

  static void _init(StepConfig cfg) {
    final en = cfg.lang == 'en';
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'nexus_steps_live',
        channelName: en ? 'Step counter' : 'عدّاد الخطوات',
        channelDescription: en
            ? "Today's steps, counted while the app is closed"
            : 'خطوات اليوم، بتنعدّ والتطبيق مسكّر',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.repeat(60000),
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
        // No wake lock: the step sensor counts in hardware while the phone
        // sleeps, so keeping the CPU awake all day would only drain the
        // battery. The minute tick may wait for the phone to wake; the count
        // never does.
        allowWakeLock: false,
      ),
    );
  }

  static Future<bool> isRunning() async {
    try {
      return await FlutterForegroundTask.isRunningService;
    } catch (caught) {
      logIgnoredError(caught, 'wearables.step_service');
      return false;
    }
  }

  /// Starts the counter if it is not running. Returns whether it is running
  /// afterwards.
  static Future<bool> start(StepConfig cfg) async {
    if (!available) return false;
    try {
      if (Platform.isAndroid) {
        // Android 14+ refuses to start a "health" service before the
        // physical-activity permission is granted.
        if (!(await Permission.activityRecognition.status).isGranted) {
          return false;
        }
        // Without it the ongoing notification is hidden (Android 13+).
        final np = await FlutterForegroundTask.checkNotificationPermission();
        if (np != NotificationPermission.granted) {
          await FlutterForegroundTask.requestNotificationPermission();
        }
      }

      _init(cfg);
      if (await isRunning()) return true;

      final now = DateTime.now();
      final s = StepCore.rollover(await StepStore.loadState(now), now);
      final (title, body) = StepCore.liveText(s.today, cfg.goal, cfg.lang);

      final r = await FlutterForegroundTask.startService(
        serviceId: _kServiceId,
        serviceTypes: Platform.isAndroid
            ? const [ForegroundServiceTypes.health]
            : null,
        notificationTitle: title,
        notificationText: body,
        notificationIcon: Platform.isAndroid
            ? const NotificationIcon(
                metaDataName: _kIconMeta,
                backgroundColor: Color(0xFFF97316),
              )
            : null,
        callback: nexusStepServiceEntry,
      );
      return r is ServiceRequestSuccess;
    } catch (e) {
      debugPrint('StepBackground: start failed: $e');
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      if (await isRunning()) await FlutterForegroundTask.stopService();
    } catch (e) {
      logIgnoredError(e, 'step_service.stop');
    }
  }

  static void send(Map<String, Object> message) {
    try {
      FlutterForegroundTask.sendDataToTask(message);
    } catch (e) {
      logIgnoredError(e, 'step_service.send');
    }
  }
}
