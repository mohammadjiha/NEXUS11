import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/utils/report_error.dart';
import '../../core/widgets/app_snackbar.dart';
import '../auth/data/auth_repository.dart';
import 'data/spotter_repository.dart';
import 'spotter_service.dart';

/// Automatic attendance: a player inside the gym's circle for 30 minutes is
/// checked in, exactly as if reception had pressed the button.
///
/// The phone records sightings while the app is open — on opening, on coming
/// back to it, and every few minutes while it stays open. The server compares
/// the first and last sighting of the visit, both stamped with SERVER time,
/// and writes the check-in at 30 minutes
/// (functions/spotter.js · onGymVisitWritten).
///
/// Android: once a sighting finds the player inside the gym, a location
/// foreground service ([_VisitWatch]) keeps following the visit with the app
/// in the background, or on any other screen, until the check-in is written,
/// the player leaves, or a few hours pass. It shows an ongoing notification
/// while it runs. It is started only while the app is on screen, so the
/// "while using the app" permission is enough — the app never asks for
/// "always" (ACCESS_BACKGROUND_LOCATION).
///
/// iOS: sightings while the app is open only, as before.
class AutoAttendance {
  AutoAttendance._();

  /// A gap longer than this starts a new visit (they left and came back).
  static const _visitGap = Duration(minutes: 45);

  /// Sightings closer together than this are skipped — enough to measure
  /// half an hour, cheap on battery and writes.
  static const _minInterval = Duration(minutes: 4);

  static DateTime? _lastWrite;
  static String? _doneForDay;
  static bool _running = false;

  static String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Silent: never asks for permission. Players only.
  static Future<void> sighting({
    required String uid,
    required String? gymId,
    required String? role,
  }) async {
    if (gymId == null || gymId.isEmpty) return;
    if ((role ?? 'player').toLowerCase() != 'player') return;
    final now = DateTime.now();
    final today = _dayKey(now);
    if (_doneForDay == today) return;
    if (_running) return;
    if (_lastWrite != null && now.difference(_lastWrite!) < _minInterval) return;
    _running = true;
    try {
      final p = await Geolocator.checkPermission();
      if (p != LocationPermission.whileInUse && p != LocationPermission.always) {
        return;
      }
      final c = await SpotterService.checkInsideGym(gymId, prompt: false);
      if (!c.inside) return;

      if (await _record(uid, gymId, today, now)) return;
      // Keep following the visit once the app leaves the screen.
      unawaited(_VisitWatch.start(uid: uid, gymId: gymId));
    } catch (e) {
      // Best effort — attendance must never get in the way of the app.
      logIgnoredError(e, 'spotter.autoAttendance');
    } finally {
      _running = false;
    }
  }

  /// Writes one sighting. True once the visit is checked in (nothing more to
  /// do today).
  static Future<bool> _record(
      String uid, String gymId, String today, DateTime now) async {
    final checkedIn = await SpotterRepository.instance
        .recordVisit(gymId, uid, today, gap: _visitGap);
    if (checkedIn) {
      _doneForDay = today;
      await _VisitWatch.stop();
      return true;
    }
    _lastWrite = now;
    return false;
  }
}

/// Android only: follows one gym visit in the background through geolocator's
/// location foreground service, writing a sighting every few minutes, so the
/// 30-minute check-in happens even when the player puts the phone away or
/// moves around the app.
///
/// Stops by itself when the check-in is written, when the player has been
/// outside the gym for a while, after [_maxRun], or on sign-out.
class _VisitWatch {
  _VisitWatch._();

  // Cancelled in stop().
  // ignore: cancel_subscriptions
  static StreamSubscription<Position>? _sub;
  static DateTime? _startedAt;
  static DateTime? _lastInside;
  static bool _writing = false;

  /// Longer than any normal session, short enough that a phone forgotten in
  /// a locker does not run the service all day.
  static const _maxRun = Duration(hours: 3);

  /// Outside the circle this long: they left. A short walk out (the car,
  /// a call) does not end the visit.
  static const _leftAfter = Duration(minutes: 20);

  static Future<void> start({required String uid, required String gymId}) async {
    if (!Platform.isAndroid || _sub != null) return;
    // Android 12+ refuses to start a foreground service from the background,
    // and the "while using" permission only covers one started on screen.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final geo = await SpotterService.gymGeo(gymId);
    if (geo == null || _sub != null) return;

    final now = DateTime.now();
    _startedAt = now;
    _lastInside = now;
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      intervalDuration: const Duration(minutes: 2),
      foregroundNotificationConfig: ForegroundNotificationConfig(
        notificationChannelName:
            L.t('Gym attendance', 'تسجيل الحضور بالنادي'),
        notificationTitle: L.t('You\'re at the gym', 'إنت بالنادي 💪'),
        notificationText: L.t(
          'Recording your attendance. Stops by itself once it\'s recorded.',
          'عم نسجّل حضورك، وبيوقف لحاله أول ما ينسجّل.',
        ),
        notificationIcon: const AndroidResource(name: 'ic_stat_nexus'),
        setOngoing: true,
      ),
    );
    try {
      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (pos) => _onPosition(uid, gymId, geo, pos),
        onError: (Object e) {
          logIgnoredError(e, 'spotter.visitWatch');
          stop();
        },
        cancelOnError: true,
      );
    } catch (e) {
      logIgnoredError(e, 'spotter.visitWatch.start');
      await stop();
    }
  }

  static Future<void> _onPosition(
      String uid, String gymId, GymGeo geo, Position pos) async {
    final now = DateTime.now();
    if (FirebaseAuth.instance.currentUser?.uid != uid ||
        now.difference(_startedAt ?? now) > _maxRun) {
      await stop();
      return;
    }
    if (!SpotterService.isInside(geo, pos)) {
      if (now.difference(_lastInside ?? now) > _leftAfter) await stop();
      return;
    }
    _lastInside = now;

    final today = AutoAttendance._dayKey(now);
    if (AutoAttendance._doneForDay == today) {
      await stop();
      return;
    }
    final last = AutoAttendance._lastWrite;
    if (_writing ||
        (last != null && now.difference(last) < AutoAttendance._minInterval)) {
      return;
    }
    _writing = true;
    try {
      await AutoAttendance._record(uid, gymId, today, now);
    } catch (e) {
      logIgnoredError(e, 'spotter.visitWatch.record');
    } finally {
      _writing = false;
    }
  }

  static Future<void> stop() async {
    final sub = _sub;
    _sub = null;
    _startedAt = null;
    _lastInside = null;
    await sub?.cancel();
  }
}

/// A one-time invitation on the player's home: turn on automatic attendance
/// (grants location while using the app). Hidden once granted, dismissed, or
/// when the gym has not set its location.
class AutoAttendanceCard extends ConsumerStatefulWidget {
  const AutoAttendanceCard({super.key});

  @override
  ConsumerState<AutoAttendanceCard> createState() => _AutoAttendanceCardState();
}

class _AutoAttendanceCardState extends ConsumerState<AutoAttendanceCard> {
  static const _prefDismissed = 'auto_attendance_dismissed';
  bool? _show;

  @override
  void initState() {
    super.initState();
    _decide();
  }

  Future<void> _decide() async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    final gymId = me?.gymId;
    if (me == null || gymId == null || gymId.isEmpty ||
        (me.role ?? 'player').toLowerCase() != 'player') {
      if (mounted) setState(() => _show = false);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_prefDismissed) ?? false) {
      if (mounted) setState(() => _show = false);
      return;
    }
    final p = await Geolocator.checkPermission();
    final granted =
        p == LocationPermission.whileInUse || p == LocationPermission.always;
    final geo = granted ? null : await SpotterService.gymGeo(gymId);
    if (mounted) setState(() => _show = !granted && geo != null);
  }

  Future<void> _enable() async {
    final me = ref.read(currentUserModelProvider).asData?.value;
    if (me == null) return;
    final c = await SpotterService.checkInsideGym(me.gymId ?? '');
    if (!mounted) return;
    final p = await Geolocator.checkPermission();
    if (!mounted) return;
    final granted =
        p == LocationPermission.whileInUse || p == LocationPermission.always;
    if (!granted) {
      AppSnackbar.auto(context, c.message);
      return;
    }
    setState(() => _show = false);
    AppSnackbar.auto(
      context,
      L.t('Done — your attendance will be recorded when you train.',
          'تمام — حضورك رح ينسجّل لحاله لما تتمرّن بالنادي ✅'),
    );
    unawaited(AutoAttendance.sighting(uid: me.uid, gymId: me.gymId, role: me.role));
  }

  Future<void> _dismiss() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefDismissed, true);
    if (mounted) setState(() => _show = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_show != true) return const SizedBox.shrink();
    return Container(
      margin: EdgeInsets.only(bottom: 1.6.h),
      padding: EdgeInsets.all(4.w),
      decoration: Ax.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10.w,
                height: 10.w,
                decoration: const BoxDecoration(
                  color: Ax.blueBg,
                  shape: BoxShape.circle,
                ),
                child: AppGlyph(PhosphorIconsDuotone.mapPin,
                    size: 16.sp, color: Ax.blueText),
              ),
              SizedBox(width: 3.w),
              Expanded(
                child: Text(
                  L.t('Automatic attendance', 'تسجيل الحضور تلقائياً'),
                  style: TextStyle(
                    fontSize: 14.sp,
                    fontWeight: FontWeight.w800,
                    color: Ax.ink,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: 0.8.h),
          Text(
            L.t(
              'Allow location while using the app, and when you\'re in the '
                  'gym for 30 minutes your attendance is recorded for you, '
                  'even with the phone in your pocket. '
                  'Your location is never stored or shared.',
              'اسمح للتطبيق بالموقع وقت استخدامه، ولما تكون بالنادي نص ساعة '
                  'حضورك بينسجّل لحاله، حتى لو التلفون بجيبتك. '
                  'موقعك ما بينحفظ وما بيتشارك.',
            ),
            style: TextStyle(fontSize: 12.5.sp, color: Ax.muted, height: 1.4),
          ),
          SizedBox(height: 1.2.h),
          Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: _enable,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Ax.orange,
                    foregroundColor: Ax.onOrange,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(vertical: 1.2.h),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(3.w),
                    ),
                  ),
                  child: Text(
                    L.t('Turn on', 'فعّل'),
                    style: TextStyle(
                      fontSize: 14.sp,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 2.w),
              TextButton(
                onPressed: _dismiss,
                child: Text(
                  L.t('Not now', 'لاحقاً'),
                  style: TextStyle(fontSize: 12.5.sp, color: Ax.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
