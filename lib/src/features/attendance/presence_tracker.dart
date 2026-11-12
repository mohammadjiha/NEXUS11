import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/utils/report_error.dart';
import '../spotter/spotter_service.dart';

/// Automatic attendance by location — the phone's side.
///
/// The phone only MEASURES: how far it is from the gym's centre and how
/// accurate the reading is (never the coordinates), plus whether the reading
/// is a mock location. It queues each measurement and sends the queue to the
/// reportPresence Cloud Function, which alone decides entry, exit, breaks and
/// lost location (functions/presence_engine.js) and writes the records.
///
/// No AI, no guessing on the phone: every rule lives on the server, where it
/// is tested and where a modified app cannot change it.
///
/// When:
///   • on opening the app and on coming back to it (players and coaches);
///   • in the background, through [_Watch]:
///       Android — geolocator's location foreground service with an ongoing
///                 notification, started while the app is on screen;
///       iOS     — background location updates (coaches, with "Always"
///                 permission), with the blue location indicator.
///     A coach is followed around their shift and while a visit is open; a
///     player until their visit is settled.
///
/// Offline: the queue is kept on the phone and sent when the connection
/// comes back. Every sample has an id, and the server skips ids and times it
/// has already seen, so a sample sent twice counts once.
class PresenceTracker {
  PresenceTracker._();

  static const _prefQueue = 'presence_queue_v1';
  static const _prefLastUnavailable = 'presence_last_unavailable';
  static const _maxQueue = 400;

  /// Foreground samples closer together than this are skipped.
  static const _minInterval = Duration(minutes: 2);

  /// What the server last said ("Inside", "ExitPending", …), for the UI.
  static final ValueNotifier<String?> phase = ValueNotifier<String?>(null);

  static DateTime? _lastSample;
  static bool _busy = false;
  static bool _flushing = false;

  // ── Samples ──────────────────────────────────────────────────────────────

  /// Takes one reading now and sends it. Never asks for permission.
  /// [role] is 'player' or 'coach'; anything else is ignored.
  static Future<void> sighting({
    required String uid,
    required String? gymId,
    required String? role,
    bool force = false,
  }) async {
    final r = (role ?? 'player').toLowerCase();
    if (gymId == null || gymId.isEmpty || (r != 'player' && r != 'coach')) {
      return;
    }
    final now = DateTime.now();
    if (_busy) return;
    if (!force &&
        _lastSample != null &&
        now.difference(_lastSample!) < _minInterval) {
      return;
    }
    _busy = true;
    try {
      final geo = await SpotterService.gymGeo(gymId);
      if (geo == null) return;
      final available = await _locationAvailable();
      if (!available) {
        await _queueUnavailable(now);
      } else {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
        await _queuePosition(geo, pos);
      }
      _lastSample = now;
      final res = await flush(gymId);
      if (available && res != null) {
        unawaited(_Watch.ensure(uid: uid, gymId: gymId, role: r, server: res));
      }
    } catch (e) {
      // Best effort: attendance must never get in the way of the app.
      logIgnoredError(e, 'attendance.sighting');
    } finally {
      _busy = false;
    }
  }

  static Future<bool> _locationAvailable() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    final p = await Geolocator.checkPermission();
    return p == LocationPermission.whileInUse || p == LocationPermission.always;
  }

  static Map<String, Object?> sampleFrom(
    GymGeo geo,
    Position pos,
    DateTime at,
  ) => {
    'id': '${at.millisecondsSinceEpoch}_${pos.accuracy.round()}',
    't': at.millisecondsSinceEpoch,
    'd': SpotterService.distanceTo(geo, pos).round(),
    'acc': pos.accuracy.round(),
    'mock': pos.isMocked,
    'kind': 'fix',
  };

  static Future<void> _queuePosition(GymGeo geo, Position pos) async {
    final now = DateTime.now();
    await _enqueue(sampleFrom(geo, pos, now));
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefLastUnavailable);
  }

  /// Location switched off or permission withdrawn: told once, so the server
  /// marks the visit "location unverified" instead of guessing.
  static Future<void> _queueUnavailable(DateTime now) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_prefLastUnavailable) ?? false) return;
    await prefs.setBool(_prefLastUnavailable, true);
    await _enqueue({
      'id': '${now.millisecondsSinceEpoch}_off',
      't': now.millisecondsSinceEpoch,
      'kind': 'unavailable',
    });
  }

  static Future<void> _enqueue(Map<String, Object?> s) async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_prefQueue) ?? <String>[];
    list.add(jsonEncode(s));
    if (list.length > _maxQueue) list.removeRange(0, list.length - _maxQueue);
    await prefs.setStringList(_prefQueue, list);
  }

  /// Sends everything queued. Returns the server's answer, or null when
  /// nothing could be sent (kept for the next try).
  static Future<Map<String, dynamic>?> flush(String gymId) async {
    if (_flushing) return null;
    _flushing = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_prefQueue) ?? <String>[];
      if (list.isEmpty) return null;
      final batch = list.take(200).toList();
      final samples = [
        for (final s in batch) jsonDecode(s) as Map<String, dynamic>,
      ];
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('reportPresence')
          .call<dynamic>(<String, dynamic>{'gymId': gymId, 'samples': samples});
      final now = prefs.getStringList(_prefQueue) ?? <String>[];
      await prefs.setStringList(_prefQueue, now.skip(batch.length).toList());
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : null;
      final p = data?['phase'];
      if (p is String) phase.value = p;
      return data;
    } catch (e) {
      // Offline or the server refused: keep the queue for the next try.
      logIgnoredError(e, 'attendance.flush');
      return null;
    } finally {
      _flushing = false;
    }
  }

  // ── Permission ───────────────────────────────────────────────────────────

  /// Asks for location while using the app (players and coaches).
  static Future<bool> requestWhileInUse() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    return p == LocationPermission.whileInUse || p == LocationPermission.always;
  }

  /// Coaches on iPhone: "Always", so the shift is followed with the app in
  /// the background. Asked only after "while using" is granted, as iOS
  /// requires, and only from a button the coach pressed.
  static Future<bool> requestAlwaysForCoach() async {
    if (!await requestWhileInUse()) return false;
    if (!Platform.isIOS) return true;
    final s = await ph.Permission.locationAlways.request();
    return s.isGranted;
  }

  static Future<bool> hasAlways() async =>
      await Geolocator.checkPermission() == LocationPermission.always;

  /// Stops everything (sign-out).
  static Future<void> stop() => _Watch.stop();
}

/// Background following of one visit or shift.
class _Watch {
  _Watch._();

  // Cancelled in stop().
  // ignore: cancel_subscriptions
  static StreamSubscription<Position>? _sub;
  static String? _uid;
  static String? _gymId;
  static String _role = 'player';
  static DateTime? _startedAt;
  static DateTime? _lastSent;
  static String? _serverPhase;
  static DateTime? _outsideSince;

  static const _sendEvery = Duration(minutes: 2);

  /// Longest run: a long shift for a coach, a long session for a player.
  static Duration get _maxRun =>
      _role == 'coach' ? const Duration(hours: 16) : const Duration(hours: 3);

  static const _active = {
    'EntryPending',
    'Inside',
    'ExitPending',
    'LocationUnverified',
  };

  static Future<void> ensure({
    required String uid,
    required String gymId,
    required String role,
    required Map<String, dynamic> server,
  }) async {
    _serverPhase = server['phase'] as String?;
    if (_sub != null) return;
    // A coach is followed whenever the server has them mid-visit, and from
    // an hour before their shift to an hour after it; a player once a visit
    // has begun.
    if (!_active.contains(_serverPhase) &&
        !(role == 'coach' && await _nearShift(uid, gymId))) {
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      // Android 12+ refuses to start a foreground service from the
      // background; iOS starts updates only from the foreground too.
      return;
    }
    if (Platform.isIOS && role != 'coach') return;
    if (Platform.isIOS && !await PresenceTracker.hasAlways()) {
      // Without "Always", iOS stops updates once the app is backgrounded.
      // Samples still come on every opening.
      return;
    }
    final geo = await SpotterService.gymGeo(gymId);
    if (geo == null || _sub != null) return;

    _uid = uid;
    _gymId = gymId;
    _role = role;
    _startedAt = DateTime.now();
    _outsideSince = null;

    final LocationSettings settings;
    if (Platform.isAndroid) {
      settings = AndroidSettings(
        accuracy: LocationAccuracy.high,
        intervalDuration: const Duration(minutes: 1),
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationChannelName: L.t(
            'Gym attendance',
            'تسجيل الحضور بالنادي',
          ),
          notificationTitle: role == 'coach'
              ? L.t('Shift attendance is on', 'تسجيل الدوام شغّال')
              : L.t('You\'re at the gym', 'إنت بالنادي 💪'),
          notificationText: L.t(
            'Checks only whether you are inside the gym. Your route is not stored.',
            'بنتأكد بس إذا إنت جوّا النادي. ما بنحفظ وين رحت.',
          ),
          notificationIcon: const AndroidResource(name: 'ic_stat_nexus'),
          setOngoing: true,
        ),
      );
    } else {
      settings = AppleSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 25,
        showBackgroundLocationIndicator: true,
      );
    }
    try {
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (pos) => _onPosition(geo, pos),
        onError: (Object e) async {
          logIgnoredError(e, 'attendance.watch');
          // Permission withdrawn or location switched off mid-visit.
          await PresenceTracker._queueUnavailable(DateTime.now());
          if (_gymId != null) await PresenceTracker.flush(_gymId!);
          await stop();
        },
        cancelOnError: true,
      );
    } catch (e) {
      logIgnoredError(e, 'attendance.watch.start');
      await stop();
    }
  }

  static Future<void> _onPosition(GymGeo geo, Position pos) async {
    final now = DateTime.now();
    final gymId = _gymId;
    if (gymId == null ||
        FirebaseAuth.instance.currentUser?.uid != _uid ||
        now.difference(_startedAt ?? now) > _maxRun) {
      await stop();
      return;
    }
    if (_lastSent != null && now.difference(_lastSent!) < _sendEvery) return;
    _lastSent = now;

    final inside = SpotterService.isInside(geo, pos);
    _outsideSince = inside ? null : (_outsideSince ?? now);
    await PresenceTracker._queuePosition(geo, pos);
    final res = await PresenceTracker.flush(gymId);
    if (res != null) _serverPhase = res['phase'] as String?;

    // Done when the server says the visit is over and they are away; the
    // queue keeps anything unsent for the next opening.
    if (!_active.contains(_serverPhase) &&
        _outsideSince != null &&
        now.difference(_outsideSince!) > const Duration(minutes: 15)) {
      await stop();
    }
  }

  static DateTime? _shiftCheckedAt;
  static bool _shiftNear = false;

  /// Is now within an hour of one of the coach's shifts (today's, or
  /// yesterday's running past midnight)? Read from their own
  /// gyms/{gymId}/coachShifts/{uid}, at most every 10 minutes.
  static Future<bool> _nearShift(String uid, String gymId) async {
    final now = DateTime.now();
    if (_shiftCheckedAt != null &&
        now.difference(_shiftCheckedAt!) < const Duration(minutes: 10)) {
      return _shiftNear;
    }
    _shiftCheckedAt = now;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('gyms')
          .doc(gymId)
          .collection('coachShifts')
          .doc(uid)
          .get();
      _shiftNear = shiftNear(doc.data(), now);
    } catch (e) {
      logIgnoredError(e, 'attendance.nearShift');
    }
    return _shiftNear;
  }

  static Future<void> stop() async {
    final sub = _sub;
    _sub = null;
    _startedAt = null;
    _lastSent = null;
    _outsideSince = null;
    await sub?.cancel();
  }
}

/// Is [now] within [margin] of a period in [shiftDoc] — the weekly
/// `schedule` ({"1": [{start, end}], …}, 1 = Monday) or the older single
/// `start`/`end`/`days`? A period ending before it starts runs past midnight.
@visibleForTesting
bool shiftNear(
  Map<String, dynamic>? shiftDoc,
  DateTime now, {
  Duration margin = const Duration(hours: 1),
}) {
  if (shiftDoc == null) return false;
  List<Map<String, dynamic>> periodsOn(DateTime day) {
    final sched = shiftDoc['schedule'];
    if (sched is Map) {
      final l = sched['${day.weekday}'];
      return l is List ? [for (final p in l) if (p is Map) Map<String, dynamic>.from(p)] : [];
    }
    final days = [for (final d in (shiftDoc['days'] as List? ?? const [])) if (d is num) d.toInt()];
    if (shiftDoc['start'] is String && shiftDoc['end'] is String &&
        (days.isEmpty || days.contains(day.weekday))) {
      return [{'start': shiftDoc['start'], 'end': shiftDoc['end']}];
    }
    return [];
  }

  DateTime? at(DateTime day, Object? hhmm) {
    if (hhmm is! String) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm);
    if (m == null) return null;
    return DateTime(day.year, day.month, day.day, int.parse(m[1]!), int.parse(m[2]!));
  }

  final today = DateTime(now.year, now.month, now.day);
  for (final day in [today.subtract(const Duration(days: 1)), today]) {
    for (final p in periodsOn(day)) {
      final s = at(day, p['start']);
      var e = at(day, p['end']);
      if (s == null || e == null) continue;
      if (!e.isAfter(s)) e = e.add(const Duration(days: 1));
      if (now.isAfter(s.subtract(margin)) && now.isBefore(e.add(margin))) return true;
    }
  }
  return false;
}
