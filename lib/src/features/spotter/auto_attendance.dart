import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sizer/sizer.dart';

import '../../../core/localization/app_localizations.dart';
import '../../core/design/app_glyph.dart';
import '../../core/design/nexus_athletic.dart';
import '../../core/widgets/app_snackbar.dart';
import '../attendance/presence_tracker.dart';
import '../auth/data/auth_repository.dart';
import 'spotter_service.dart';

/// Automatic attendance for players: inside the gym's circle for 30 minutes
/// (the club can change it) and the day's check-in is written for them,
/// exactly as if reception had pressed the button.
///
/// The measuring and the background following live in PresenceTracker; the
/// decision is the server's (functions/attendance.js · presence_engine.js):
/// a stay that is interrupted by a confirmed exit starts again from zero, so
/// two short visits are never added together.
class AutoAttendance {
  AutoAttendance._();

  /// Silent: never asks for permission.
  static Future<void> sighting({
    required String uid,
    required String? gymId,
    required String? role,
  }) =>
      PresenceTracker.sighting(uid: uid, gymId: gymId, role: role);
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
                  'Location fixes are sent to verify attendance and buffered temporarily offline.',
              'اسمح للتطبيق بالموقع وقت استخدامه، ولما تكون بالنادي نص ساعة '
                  'حضورك بينسجّل لحاله، حتى لو التلفون بجيبتك. '
                  'قراءات الموقع بتنبعت للتحقق من الحضور وبتنحفظ مؤقتاً بدون إنترنت.',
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
