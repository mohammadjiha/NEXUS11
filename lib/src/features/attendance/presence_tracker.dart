import 'dart:async';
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
import 'presence_queue.dart';

/// Automatic attendance by location — the phone's side.
///
/// The phone only MEASURES: how far it is from the gym's centre and how
/// accurate the reading is, together with a transient location fix, plus whether the reading
/// is a mock location. It queues each measurement and sends the queue to the
/// reportPresence Cloud Function, which alone decides entry, exit, breaks and
/// lost location (functions/presence_engine.js) and writes the records.
///
/// The server computes distance against the club's location. GPS data remains
/// device evidence, not a tamper-proof proof of physical presence.
///
/// When:
///   • on opening the app and on coming back to it (players and coaches);
///   • in the background, through [_Watch]:
///       Android — geolocator's location foreground service with an ongoing
///                 notification, started while the app is on screen;
///       iOS     — background updates for both roles, started in the foreground
///                 with granted location access and the blue indicator.
///     A coach is followed around their shift and while a visit is open; a
///     player until their visit is settled.
///
/// Offline: the queue is kept on the phone and sent when the connection
/// comes back. Every sample has an id, and the server skips ids and times it
/// has already seen, so a sample sent twice counts once.
class PresenceTracker {
  PresenceTracker._();

  static String? _scopeUid;
  static String? _scopeGym;
  static int _generation = 0;
  // One process-lifetime observer also covers forced logout and account deletion.
  // ignore: cancel_subscriptions
  static StreamSubscription<User?>? _authChanges;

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
    if (FirebaseAuth.instance.currentUser?.uid != uid) return;
    if (_scopeUid != uid || _scopeGym != gymId) {
      await stop();
      _scopeUid = uid;
      _scopeGym = gymId;
    }
    _authChanges ??= FirebaseAuth.instance.authStateChanges().listen((user) {
      if (_scopeUid != null && user?.uid != _scopeUid) {
        unawaited(stop());
      }
    });
    final generation = _generation;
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
      var nearGym = false;
      if (!available) {
        await _queueUnavailable(uid, gymId, now);
      } else {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 15),
          ),
        );
        await _queuePosition(uid, gymId, geo, pos);
        nearGym = SpotterService.isInside(geo, pos);
      }
      if (generation != _generation ||
          FirebaseAuth.instance.currentUser?.uid != uid) {
        return;
      }
      _lastSample = now;
      // Start the stream even if the first upload failed; its outbox keeps fixes.
      if (available) {
        unawaited(
          _Watch.ensure(
            uid: uid,
            gymId: gymId,
            role: r,
            server: {
              'phase': phase.value ?? (nearGym ? 'EntryPending' : 'Outside'),
            },
          ),
        );
      }
      final result = await flush(gymId, uid: uid);
      if (result != null && generation == _generation) {
        await _Watch.ensure(uid: uid, gymId: gymId, role: r, server: result);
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
    // Compatibility with the previous server; the new server ignores d.
    'd': SpotterService.distanceTo(geo, pos).round(),
    'lat': pos.latitude,
    'lng': pos.longitude,
    'acc': pos.accuracy.round(),
    'mock': pos.isMocked,
    'kind': 'fix',
  };

  static Future<void> _queuePosition(
    String uid,
    String gymId,
    GymGeo geo,
    Position pos,
  ) async {
    // Never fabricate a fresh heartbeat from a cached/stale GPS reading.
    final now = DateTime.now();
    if (now.difference(pos.timestamp).abs() > const Duration(minutes: 5) ||
        !pos.accuracy.isFinite ||
        pos.accuracy < 0) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await PresenceQueue(
      prefs,
    ).add(uid, gymId, sampleFrom(geo, pos, pos.timestamp));
  }

  static Future<void> _queueUnavailable(
    String uid,
    String gymId,
    DateTime now,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await PresenceQueue(prefs).add(uid, gymId, {
      'id': '${now.millisecondsSinceEpoch}_off',
      't': now.millisecondsSinceEpoch,
      'kind': 'unavailable',
    });
  }

  static Future<Map<String, dynamic>?> flush(
    String gymId, {
    required String uid,
  }) async {
    if (_flushing || FirebaseAuth.instance.currentUser?.uid != uid) return null;
    _flushing = true;
    final generation = _generation;
    try {
      final queue = PresenceQueue(await SharedPreferences.getInstance());
      final samples = await queue.batch(uid, gymId);
      if (samples.isEmpty ||
          FirebaseAuth.instance.currentUser?.uid != uid ||
          generation != _generation) {
        return null;
      }
      final res = await FirebaseFunctions.instanceFor(region: 'us-central1')
          .httpsCallable('reportPresence')
          .call<dynamic>({
            'gymId': gymId,
            'subjectUid': uid,
            'samples': samples,
          })
          .timeout(const Duration(seconds: 20));
      await queue.acknowledge(
        uid,
        gymId,
        samples.map((s) => '${s['id']}').toSet(),
      );
      if (generation != _generation ||
          FirebaseAuth.instance.currentUser?.uid != uid) {
        return null;
      }
      final data = res.data is Map
          ? Map<String, dynamic>.from(res.data as Map)
          : null;
      final p = data?['phase'];
      if (p is String) phase.value = p;
      return data;
    } catch (e) {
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
  static Future<void> stop() async {
    _generation++;
    _scopeUid = null;
    _scopeGym = null;
    _lastSample = null;
    phase.value = null;
    await _Watch.stop();
  }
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
    // Both roles use an explicitly started, visible background location session.
    if (!await PresenceTracker._locationAvailable()) return;
    final geo = await SpotterService.gymGeo(gymId);
    if (geo == null ||
        _sub != null ||
        FirebaseAuth.instance.currentUser?.uid != uid ||
        PresenceTracker._scopeUid != uid ||
        PresenceTracker._scopeGym != gymId) {
      return;
    }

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
            'Sends location fixes to verify attendance. Offline fixes are stored temporarily.',
            'بنرسل قراءات موقع لتأكيد الحضور، وبنحفظها مؤقتاً بدون إنترنت.',
          ),
          notificationIcon: const AndroidResource(name: 'ic_stat_nexus'),
          setOngoing: true,
          enableWakeLock: true,
        ),
      );
    } else {
      settings = AppleSettings(
        accuracy: LocationAccuracy.high,
        showBackgroundLocationIndicator: true,
      );
    }
    try {
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (pos) => _onPosition(geo, pos),
        onError: (Object e) async {
          logIgnoredError(e, 'attendance.watch');
          // Permission withdrawn or location switched off mid-visit.
          await PresenceTracker._queueUnavailable(uid, gymId, DateTime.now());
          await PresenceTracker.flush(gymId, uid: uid);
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
    final uid = _uid;
    if (gymId == null ||
        uid == null ||
        FirebaseAuth.instance.currentUser?.uid != _uid ||
        now.difference(_startedAt ?? now) > _maxRun) {
      await stop();
      return;
    }
    if (_lastSent != null && now.difference(_lastSent!) < _sendEvery) return;
    _lastSent = now;

    final inside = SpotterService.isInside(geo, pos);
    _outsideSince = inside ? null : (_outsideSince ?? now);
    await PresenceTracker._queuePosition(uid, gymId, geo, pos);
    final res = await PresenceTracker.flush(gymId, uid: uid);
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
    _uid = null;
    _gymId = null;
    _shiftCheckedAt = null;
    _shiftNear = false;
    _serverPhase = null;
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
      return l is List
          ? [
              for (final p in l)
                if (p is Map) Map<String, dynamic>.from(p),
            ]
          : [];
    }
    final days = [
      for (final d in (shiftDoc['days'] as List? ?? const []))
        if (d is num) d.toInt(),
    ];
    if (shiftDoc['start'] is String &&
        shiftDoc['end'] is String &&
        (days.isEmpty || days.contains(day.weekday))) {
      return [
        {'start': shiftDoc['start'], 'end': shiftDoc['end']},
      ];
    }
    return [];
  }

  DateTime? at(DateTime day, Object? hhmm) {
    if (hhmm is! String) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm);
    if (m == null) return null;
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(m[1]!),
      int.parse(m[2]!),
    );
  }

  final today = DateTime(now.year, now.month, now.day);
  for (final day in [today.subtract(const Duration(days: 1)), today]) {
    for (final p in periodsOn(day)) {
      final s = at(day, p['start']);
      var e = at(day, p['end']);
      if (s == null || e == null) continue;
      if (!e.isAfter(s)) e = e.add(const Duration(days: 1));
      if (now.isAfter(s.subtract(margin)) && now.isBefore(e.add(margin))) {
        return true;
      }
    }
  }
  return false;
}
