import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:nexus/src/core/utils/report_error.dart';
import 'package:pedometer/pedometer.dart';

import '../services/health_service.dart';
import '../services/pedometer_service.dart';
import 'ios_step_channel.dart';
import 'step_core.dart';
import 'step_notifier.dart';
import 'step_service.dart';
import 'step_state.dart';
import 'step_store.dart';

/// Today's step count, live, for the app's screens.
///
/// WHERE THE NUMBER COMES FROM
/// ───────────────────────────
///  • Android with the background counter running (off for now — see
///    StepBackground.androidEnabled): the service owns the
///    count (it has been listening all day); the app just shows what the
///    service sends, the instant it sends it.
///  • Android without it (switched off, or permission refused): the app
///    listens to the step sensor itself while it is open.
///  • iPhone: "steps since midnight" from the motion chip, live — exact even
///    for the hours the app was closed.
///
/// On top of any of these, Apple Health / Health Connect is asked once per
/// session: they also count steps the phone never felt (a watch on the
/// wrist, the phone on a desk), and when they are ahead the count jumps to
/// them and carries on from there.
class StepTracker {
  StepTracker._();
  static final StepTracker instance = StepTracker._();

  /// A stream of today's steps for one listener (the steps provider).
  /// Starts with the stored figure at once, so a screen never waits for the
  /// sensor to say something.
  Stream<int> watchToday() {
    _StepSession? session;
    late final StreamController<int> out;
    out = StreamController<int>(
      onListen: () {
        session = _StepSession(out)..start();
      },
      onCancel: () async {
        await session?.stop();
        await out.close();
      },
    );
    return out.stream;
  }

  /// Today's count as last stored (for the coach sync).
  Future<int> todayNow() async {
    final now = DateTime.now();
    return StepCore.rollover(await StepStore.loadState(now), now).today;
  }

  /// Starts the background counter if the player wants it and the phone
  /// allows it. Returns true only when it was started just now (so the caller
  /// can switch its live view over to it).
  Future<bool> ensureBackground() async {
    if (!StepBackground.available) return false;
    final cfg = await StepStore.loadConfig();
    if (!cfg.background) {
      await StepBackground.stop();
      return false;
    }
    if (await StepBackground.isRunning()) return false;
    if (Platform.isAndroid &&
        !await PedometerService.instance.ensurePermission()) {
      return false;
    }
    return StepBackground.start(cfg);
  }
}

class _StepSession {
  _StepSession(this.out);

  final StreamController<int> out;

  StepState? _s;
  StepConfig _cfg = const StepConfig();

  /// Android only: the background service is the source.
  bool _viaService = false;

  /// Whether THIS isolate should send the walking notifications. Not while
  /// the background handler runs — it sends them, and two senders would
  /// mean two of every notification.
  bool _alertsHere = false;

  StreamSubscription<Object?>? _source;
  String? _iosSourceDay;
  DataCallback? _fromService;
  Timer? _timer;
  bool _stopped = false;

  Future<void> _queue = Future<void>.value();
  DateTime _lastSave = DateTime.fromMillisecondsSinceEpoch(0);
  bool _dirty = false;
  int _emitted = -1;

  static const _saveEvery = Duration(seconds: 20);

  void _serial(Future<void> Function() job) {
    _queue = _queue.then((_) async {
      if (_stopped) return;
      try {
        await job();
      } catch (e) {
        debugPrint('StepTracker: $e');
      }
    });
  }

  void start() => _serial(_start);

  Future<void> _start() async {
    final now = DateTime.now();
    _cfg = await StepStore.loadConfig();
    _s = StepCore.rollover(await StepStore.loadState(now), now);
    _emit();

    final serviceRunning = await StepBackground.isRunning();
    _viaService = Platform.isAndroid && serviceRunning;
    _alertsHere = !serviceRunning;
    if (_alertsHere) await StepNotifier.init(ownIsolate: false, lang: _cfg.lang);

    if (_viaService) {
      _fromService = _onServiceData;
      FlutterForegroundTask.addTaskDataCallback(_fromService!);
      StepBackground.send(<String, Object>{'cmd': 'ping'});
    } else if (Platform.isAndroid) {
      if (await PedometerService.instance.ensurePermission()) {
        _source = Pedometer.stepCountStream.listen(
          (e) => _serial(() => _onRaw(e.steps)),
          onError: (Object e) => debugPrint('StepTracker: sensor: $e'),
          cancelOnError: false,
        );
      }
    } else if (Platform.isIOS) {
      _listenIos();
    }

    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _serial(_tick),
    );

    unawaited(_anchorFromHealth());
  }

  void _listenIos() {
    _iosSourceDay = stepDayKey(DateTime.now());
    _source = IosStepChannel.live().listen(
      (e) => _serial(() => _onIos(e.day, e.steps)),
      onError: (Object e) => debugPrint('StepTracker: motion: $e'),
      cancelOnError: false,
    );
  }

  void _onServiceData(Object data) {
    if (data is! Map || data['type'] != 'steps') return;
    final day = data['day'];
    final steps = data['steps'];
    if (day is! String || steps is! int) return;
    final s = _s;
    if (s == null) return;
    final now = DateTime.now();
    if (day != stepDayKey(now)) return;
    // The service is the authority here: take its figure as is.
    _s = StepCore.rollover(s, now).copyWith(today: steps);
    _emit();
  }

  Future<void> _onRaw(int raw) async {
    final now = DateTime.now();
    final before = _s!;
    await _commit(before, StepCore.applyRaw(before, raw, now), now);
  }

  Future<void> _onIos(String day, int steps) async {
    final now = DateTime.now();
    final before = _s!;
    await _commit(
      before,
      StepCore.applyToday(before, steps, now, forDay: day),
      now,
    );
  }

  Future<void> _tick() async {
    final now = DateTime.now();
    final before = _s!;

    if (_viaService) {
      // Only the day can change here; the service sends the count.
      _s = StepCore.rollover(before, now);
      _emit();
      return;
    }

    // The goal or the alerts switch may have changed on another screen.
    _cfg = await StepStore.loadConfig();

    if (Platform.isIOS && _iosSourceDay != stepDayKey(now)) {
      // Past midnight: the live query still counts from YESTERDAY's
      // midnight. Start a new one from today's.
      await _source?.cancel();
      _listenIos();
    }

    final after = Platform.isAndroid && _source != null && before.lastRaw != null
        ? StepCore.tracked(before, now)
        : StepCore.rollover(before, now);
    await _commit(before, after, now, forceSave: _dirty);
  }

  Future<void> _commit(
    StepState before,
    StepState after,
    DateTime now, {
    bool forceSave = false,
  }) async {
    if (before.day != after.day && before.today > 0) {
      await StepStore.recordDay(before.day, before.today);
    }

    var s = after;
    if (_alertsHere) {
      final (withAlerts, alerts) = StepCore.dueAlerts(
        s,
        _cfg,
        now,
        includeIdle: false,
      );
      s = withAlerts;
      for (final a in alerts) {
        await StepNotifier.show(a);
      }
      if (alerts.isNotEmpty) forceSave = true;
    }
    _s = s;

    if (forceSave ||
        before.day != s.day ||
        before.base != s.base ||
        now.difference(_lastSave) >= _saveEvery) {
      await _save(now);
    } else if (s.today != before.today) {
      _dirty = true;
    }
    _emit();
  }

  Future<void> _save(DateTime now) async {
    final s = _s;
    if (s == null) return;
    _s = await StepStore.saveState(s);
    if (_s!.today > 0) await StepStore.recordDay(_s!.day, _s!.today);
    _lastSave = now;
    _dirty = false;
  }

  /// Apple Health / Health Connect, once per session.
  Future<void> _anchorFromHealth() async {
    int health;
    try {
      health = await healthService.getTodaySteps();
    } catch (caught) {
      logIgnoredError(caught, 'wearables.step_tracker');
      return;
    }
    if (health <= 0 || _stopped) return;
    final day = stepDayKey(DateTime.now());

    if (_viaService) {
      StepBackground.send(<String, Object>{
        'cmd': 'anchor',
        'steps': health,
        'day': day,
      });
      return;
    }
    _serial(() async {
      final now = DateTime.now();
      if (stepDayKey(now) != day) return;
      final before = _s!;
      await _commit(
        before,
        StepCore.anchor(before, health, now),
        now,
        forceSave: true,
      );
    });
  }

  void _emit() {
    final s = _s;
    if (s == null || out.isClosed) return;
    if (s.today == _emitted) return;
    _emitted = s.today;
    out.add(s.today);
  }

  Future<void> stop() async {
    // Flag first: jobs still queued are skipped, and one already running
    // finishes before anything is torn down — so nothing it sets up (a
    // sensor subscription, the timer) outlives the session.
    _stopped = true;
    await _queue;
    _timer?.cancel();
    _timer = null;
    if (_fromService != null) {
      FlutterForegroundTask.removeTaskDataCallback(_fromService!);
      _fromService = null;
    }
    await _source?.cancel();
    _source = null;
    if (_dirty && !_viaService) await _save(DateTime.now());
  }
}
